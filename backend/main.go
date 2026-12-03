package main

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

//go:embed web/*
var web embed.FS

// Keep the static OCR allowlist closed to traversal and arbitrary embedded files.
var ocrCoreAsset = regexp.MustCompile(`^/ocr/tesseract-core(?:-(?:simd|relaxedsimd))?(?:-lstm)?\.wasm(?:\.js)?$`)

func allowedOCRAsset(path string) bool {
	switch path {
	case "/ocr/available.json", "/ocr/tesseract.min.js", "/ocr/worker.min.js", "/ocr/eng.traineddata.gz":
		return true
	}
	return ocrCoreAsset.MatchString(path)
}

type Record struct {
	ID               string `json:"id"`
	Kind             string `json:"kind"`
	Title            string `json:"title"`
	Body             string `json:"body"`
	Project          string `json:"project"`
	Due              string `json:"due"`
	Start            string `json:"start"`
	End              string `json:"end"`
	Done             bool   `json:"done"`
	CompletedAt      string `json:"completedAt,omitempty"`
	Parent           string `json:"parent,omitempty"`
	EstimatedMinutes int    `json:"estimatedMinutes,omitempty"`
	AllDay           *bool  `json:"allDay,omitempty"`
	CalendarOverride bool   `json:"calendarOverride,omitempty"`
	Deleted          bool   `json:"deleted"`
	Source           string `json:"source"`
	Model            string `json:"model"`
	Created          string `json:"created"`
	Revision         int64  `json:"revision"`
}
type Mutation struct {
	ID     string `json:"id"`
	Base   int64  `json:"base"`
	Record Record `json:"record"`
}
type Conflict struct {
	ID       string `json:"id"`
	Local    Record `json:"local"`
	Server   Record `json:"server"`
	Resolved bool   `json:"resolved"`
}
type Result struct {
	History  string    `json:"history,omitempty"`
	Record   *Record   `json:"record,omitempty"`
	Conflict *Conflict `json:"conflict,omitempty"`
}
type Change struct {
	Record   *Record   `json:"record,omitempty"`
	Conflict *Conflict `json:"conflict,omitempty"`
}
type Page struct {
	History string   `json:"history"`
	Cursor  int64    `json:"cursor"`
	Changes []Change `json:"changes"`
	More    bool     `json:"more"`
	Reset   bool     `json:"reset,omitempty"`
}
type service struct {
	mu     sync.Mutex
	db     *database
	tokens []string
	tick   *tickConnector
}

var idPattern = regexp.MustCompile(`^[a-zA-Z0-9_-]{1,128}$`)

func validRecord(r Record) bool {
	if (r.AllDay != nil || r.CalendarOverride) && r.Kind != "event" {
		return false
	}
	if r.AllDay != nil && *r.AllDay {
		a, ae := time.Parse("2006-01-02", r.Start)
		b, be := time.Parse("2006-01-02", r.End)
		if ae != nil || be != nil || !b.After(a) {
			return false
		}
	}
	switch r.Kind {
	case "task", "subject", "project", "event", "source", "overview", "setting", "suggestion":
	default:
		return false
	}
	return idPattern.MatchString(r.ID) && len(r.Title) <= 1000 && len(r.Body) <= 200000 && len(r.Project) <= 256 && len(r.Source) <= 1000 && len(r.Model) <= 256 && len(r.Due) <= 100 && len(r.Start) <= 100 && len(r.End) <= 100 && len(r.Created) <= 100 && len(r.CompletedAt) <= 100 && (r.Parent == "" || idPattern.MatchString(r.Parent)) && r.EstimatedMinutes >= 0 && r.EstimatedMinutes <= 525600
}
func encode(v any) string {
	b, e := json.Marshal(v)
	if e != nil {
		panic(e)
	}
	return string(b)
}
func decode[T any](v string) (T, error) { var t T; e := json.Unmarshal([]byte(v), &t); return t, e }
func (s *service) next() (int64, error) {
	r, e := s.db.query("UPDATE sequence SET n=n+1 RETURNING n")
	if e != nil {
		return 0, e
	}
	n, e := strconv.ParseInt(r[0][0], 10, 64)
	if e != nil {
		return 0, e
	}
	_, e = s.db.query("INSERT INTO sync_history(seq, token) VALUES(?, lower(hex(randomblob(16))))", r[0][0])
	return n, e
}

var errHistoryMismatch = errors.New("workspace history changed")

func (s *service) checkHistory(history string) error {
	if history == "" {
		return nil // Bootstrap reads and internal callers already operating on this database.
	}
	seq, token, ok := strings.Cut(history, ":")
	n, err := strconv.ParseInt(seq, 10, 64)
	if !ok || err != nil || n < 0 || len(token) != 32 {
		return errHistoryMismatch
	}
	rows, err := s.db.query("SELECT 1 FROM sync_history WHERE seq=CAST(? AS INTEGER) AND token=?", seq, token)
	if err != nil {
		return err
	}
	if len(rows) == 0 {
		return errHistoryMismatch
	}
	return nil
}

func (s *service) history() (int64, string, error) {
	rows, err := s.db.query("SELECT n, token FROM sequence JOIN sync_history ON seq=n")
	if err != nil {
		return 0, "", err
	}
	if len(rows) != 1 {
		return 0, "", errors.New("missing workspace history")
	}
	n, err := strconv.ParseInt(rows[0][0], 10, 64)
	return n, rows[0][0] + ":" + rows[0][1], err
}
func (s *service) record(id string) (Record, error) {
	r, e := s.db.query("SELECT payload FROM records WHERE id=?", id)
	if e != nil {
		return Record{}, e
	}
	if len(r) == 0 {
		return Record{ID: id}, nil
	}
	return decode[Record](r[0][0])
}
func (s *service) saveRecord(r Record) (Record, error) {
	old, e := s.record(r.ID)
	if e != nil {
		return r, e
	}
	// Completion time is server-owned; older clients can omit the field.
	r.CompletedAt = ""
	if r.Kind == "task" && r.Done {
		if old.Done {
			r.CompletedAt = old.CompletedAt
		} else {
			r.CompletedAt = time.Now().UTC().Format(time.RFC3339)
		}
	}
	n, e := s.next()
	if e != nil {
		return r, e
	}
	r.Revision = n
	_, e = s.db.query("INSERT INTO records(id,seq,payload) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET seq=excluded.seq,payload=excluded.payload", r.ID, strconv.FormatInt(n, 10), encode(r))
	return r, e
}
func (s *service) saveConflict(c Conflict) error {
	n, e := s.next()
	if e != nil {
		return e
	}
	_, e = s.db.query("INSERT INTO conflicts(id,seq,payload) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET seq=excluded.seq,payload=excluded.payload", c.ID, strconv.FormatInt(n, 10), encode(c))
	return e
}

// transaction keeps revision increments, records, and mutation receipts atomic.
func (s *service) transaction(f func() error) error {
	if _, e := s.db.query("BEGIN IMMEDIATE"); e != nil {
		return e
	}
	if e := f(); e != nil {
		s.db.query("ROLLBACK")
		return e
	}
	if _, e := s.db.query("COMMIT"); e != nil {
		s.db.query("ROLLBACK")
		return e
	}
	return nil
}

// mutate checks the database history and base revision before accepting an edit.
// Replaying an identical mutation returns its receipt; stale edits are preserved as conflicts.
func (s *service) mutate(m Mutation, history string) (res Result, e error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	e = s.transaction(func() error {
		if err := s.checkHistory(history); err != nil {
			return err
		}
		hash := sha256.Sum256([]byte(encode(m)))
		fingerprint := hex.EncodeToString(hash[:])
		r, err := s.db.query("SELECT payload,request_hash FROM receipts WHERE id=?", m.ID)
		if err != nil {
			return err
		}
		if len(r) > 0 {
			if r[0][1] != fingerprint {
				return errDuplicateMutation
			}
			res, err = decode[Result](r[0][0])
			return err
		}
		old, err := s.record(m.Record.ID)
		if err != nil {
			return err
		}
		if old.Revision != m.Base {
			c := Conflict{ID: m.ID, Local: m.Record, Server: old}
			if err = s.saveConflict(c); err != nil {
				return err
			}
			res.Conflict = &c
		} else {
			v, err := s.saveRecord(m.Record)
			if err != nil {
				return err
			}
			res.Record = &v
		}
		_, err = s.db.query("INSERT INTO receipts(id,payload,request_hash) VALUES(?,?,?)", m.ID, encode(res), fingerprint)
		return err
	})
	if e == nil {
		_, res.History, e = s.history()
	}
	return
}

var errMissing = errors.New("conflict not found")
var errDuplicateMutation = errors.New("mutation ID already used for another payload")

// resolve revalidates the server revision before applying an explicit conflict choice.
func (s *service) resolve(id, choice string, expected int64, history string) (res Result, e error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	e = s.transaction(func() error {
		if err := s.checkHistory(history); err != nil {
			return err
		}
		rows, err := s.db.query("SELECT payload FROM conflicts WHERE id=?", id)
		if err != nil {
			return err
		}
		if len(rows) == 0 {
			return errMissing
		}
		c, err := decode[Conflict](rows[0][0])
		if err != nil {
			return err
		}
		if c.Resolved {
			res.Conflict = &c
			return nil
		}
		current, err := s.record(c.Local.ID)
		if err != nil {
			return err
		}
		if current.Revision != expected || current.Revision != c.Server.Revision {
			c.Server = current
			res.Conflict = &c
			return s.saveConflict(c)
		}
		if choice == "local" {
			v, err := s.saveRecord(c.Local)
			if err != nil {
				return err
			}
			res.Record = &v
		}
		c.Resolved = true
		res.Conflict = &c
		return s.saveConflict(c)
	})
	if e == nil {
		_, res.History, e = s.history()
	}
	return
}

// changes returns a bounded revision-ordered page; the history identifier detects restores.
func (s *service) changes(after int64, history string) (Page, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	p := Page{Cursor: after, Changes: []Change{}}
	if e := s.checkHistory(history); e != nil {
		return p, e
	}
	maxSeq, latest, e := s.history()
	if e != nil {
		return p, e
	}
	p.History = latest
	if after > maxSeq {
		p.Cursor = 0
		p.Reset = true
		return p, nil
	}
	rows, e := s.db.query("SELECT seq,payload,kind FROM (SELECT seq,payload,'r' AS kind FROM records UNION ALL SELECT seq,payload,'c' AS kind FROM conflicts) WHERE seq>CAST(? AS INTEGER) ORDER BY seq LIMIT 51", strconv.FormatInt(after, 10))
	if e != nil {
		return p, e
	}
	if len(rows) > 50 {
		p.More = true
		rows = rows[:50]
	}
	bytes := 0
	for _, r := range rows {
		if bytes+len(r[1]) > 1<<20 && len(p.Changes) > 0 {
			p.More = true
			break
		}
		bytes += len(r[1])
		p.Cursor, _ = strconv.ParseInt(r[0], 10, 64)
		var c Change
		if r[2] == "r" {
			v, e := decode[Record](r[1])
			if e != nil {
				return p, e
			}
			c.Record = &v
		} else {
			v, e := decode[Conflict](r[1])
			if e != nil {
				return p, e
			}
			c.Conflict = &v
		}
		p.Changes = append(p.Changes, c)
	}
	return p, nil
}
func write(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}
func writeHistoryMismatch(w http.ResponseWriter, err error) bool {
	if !errors.Is(err, errHistoryMismatch) {
		return false
	}
	write(w, http.StatusPreconditionFailed, map[string]string{"error": "workspace history changed"})
	return true
}

func read(w http.ResponseWriter, r *http.Request, v any) bool {
	// JSON escapes can expand each byte of a valid record by up to six bytes.
	r.Body = http.MaxBytesReader(w, r.Body, 2<<20)
	d := json.NewDecoder(r.Body)
	d.DisallowUnknownFields()
	if d.Decode(v) != nil || d.Decode(new(any)) != io.EOF {
		write(w, 400, map[string]string{"error": "invalid request"})
		return false
	}
	return true
}
func (s *service) auth(r *http.Request) bool {
	t := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
	if t == r.Header.Get("Authorization") {
		return false
	}
	ok := 0
	for _, k := range s.tokens {
		ok |= subtle.ConstantTimeCompare([]byte(t), []byte(k))
	}
	return ok == 1
}

// handler keeps the public static shell separate from token-authenticated workspace APIs.
func (s *service) handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/ticktick/publish/projects", s.tickPublishHandler)
	mux.HandleFunc("POST /api/ticktick/publish", s.tickPublishHandler)
	mux.HandleFunc("POST /api/ticktick/refresh", func(w http.ResponseWriter, r *http.Request) {
		if s.tick == nil {
			write(w, 200, tickStatus{})
			return
		}
		write(w, 200, s.tick.requestRefresh())
	})
	mux.HandleFunc("GET /api/ticktick/status", func(w http.ResponseWriter, r *http.Request) {
		if s.tick == nil {
			write(w, 200, tickStatus{})
			return
		}
		write(w, 200, s.tick.snapshot())
	})
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) { write(w, 200, map[string]string{"status": "ok"}) })
	mux.HandleFunc("GET /api/sync/changes", func(w http.ResponseWriter, r *http.Request) {
		a, e := strconv.ParseInt(r.URL.Query().Get("after"), 10, 64)
		if e != nil || a < 0 {
			write(w, 400, map[string]string{"error": "invalid cursor"})
			return
		}
		history := r.Header.Get("DayOS-History")
		if a != 0 && history == "" {
			write(w, http.StatusPreconditionRequired, map[string]string{"error": "workspace history required"})
			return
		}
		p, e := s.changes(a, history)
		if writeHistoryMismatch(w, e) {
			return
		}
		if e != nil {
			log.Print(e)
			write(w, 500, map[string]string{"error": "database failure"})
			return
		}
		write(w, 200, p)
	})
	legacySync := func(w http.ResponseWriter, _ *http.Request) {
		write(w, http.StatusPreconditionRequired, map[string]string{"error": "update the DayOS client before synchronizing"})
	}
	mux.HandleFunc("GET /api/changes", legacySync)
	mux.HandleFunc("POST /api/mutations", legacySync)
	mux.HandleFunc("POST /api/conflicts/resolve", legacySync)
	mux.HandleFunc("POST /api/sync/mutations", func(w http.ResponseWriter, r *http.Request) {
		var m Mutation
		if !read(w, r, &m) {
			return
		}
		if !idPattern.MatchString(m.ID) || m.Base < 0 || !validRecord(m.Record) {
			write(w, 400, map[string]string{"error": "invalid record"})
			return
		}
		history := r.Header.Get("DayOS-History")
		if history == "" {
			write(w, http.StatusPreconditionRequired, map[string]string{"error": "workspace history required"})
			return
		}
		v, e := s.mutate(m, history)
		if writeHistoryMismatch(w, e) {
			return
		}
		if e != nil {
			if errors.Is(e, errDuplicateMutation) {
				write(w, 409, map[string]string{"error": "mutation ID already used"})
				return
			}
			log.Print(e)
			write(w, 500, map[string]string{"error": "database failure"})
			return
		}
		write(w, 200, v)
	})
	mux.HandleFunc("POST /api/sync/conflicts/resolve", func(w http.ResponseWriter, r *http.Request) {
		var v struct {
			ID       string `json:"id"`
			Choice   string `json:"choice"`
			Expected int64  `json:"expected"`
		}
		if !read(w, r, &v) {
			return
		}
		if !idPattern.MatchString(v.ID) || (v.Choice != "local" && v.Choice != "server") {
			write(w, 400, map[string]string{"error": "invalid choice"})
			return
		}
		history := r.Header.Get("DayOS-History")
		if history == "" {
			write(w, http.StatusPreconditionRequired, map[string]string{"error": "workspace history required"})
			return
		}
		res, e := s.resolve(v.ID, v.Choice, v.Expected, history)
		if writeHistoryMismatch(w, e) {
			return
		}
		if e != nil {
			if errors.Is(e, errMissing) {
				write(w, 404, map[string]string{"error": "not found"})
			} else {
				log.Print(e)
				write(w, 500, map[string]string{"error": "database failure"})
			}
			return
		}
		write(w, 200, res)
	})
	mux.HandleFunc("GET /", func(w http.ResponseWriter, r *http.Request) {
		name := map[string]string{"/": "index.html", "/app.js": "app.js", "/recurrence.js": "recurrence.js", "/ocr.js": "ocr.js", "/style.css": "style.css"}[r.URL.Path]
		if name == "" && allowedOCRAsset(r.URL.Path) {
			name = strings.TrimPrefix(r.URL.Path, "/")
		}
		if name == "" {
			http.NotFound(w, r)
			return
		}
		data, e := web.ReadFile("web/" + name)
		if e != nil {
			http.NotFound(w, r)
			return
		}
		contentType := map[string]string{"index.html": "text/html; charset=utf-8", "app.js": "text/javascript; charset=utf-8", "recurrence.js": "text/javascript; charset=utf-8", "ocr.js": "text/javascript; charset=utf-8", "style.css": "text/css; charset=utf-8"}[name]
		if strings.HasPrefix(name, "ocr/") {
			switch {
			case strings.HasSuffix(name, ".js"):
				contentType = "text/javascript; charset=utf-8"
			case strings.HasSuffix(name, ".wasm"):
				contentType = "application/wasm"
			case strings.HasSuffix(name, ".json"):
				contentType = "application/json"
			default:
				contentType = "application/octet-stream"
			}
			// Worker-side Emscripten compilation only. Main app retains its strict script policy.
			if name == "ocr/worker.min.js" {
				w.Header().Set("Content-Security-Policy", "default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; connect-src 'self'; object-src 'none'; base-uri 'none'")
			}
		}
		w.Header().Set("Content-Type", contentType)
		w.Write(data)
	})
	slots := make(chan struct{}, 8)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("Permissions-Policy", "camera=(), microphone=(), geolocation=()")
		w.Header().Set("Content-Security-Policy", "default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'self'; img-src 'self'; object-src 'none'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
		if strings.HasPrefix(r.URL.Path, "/api/") && !s.auth(r) {
			write(w, 401, map[string]string{"error": "unauthorized"})
			return
		}
		if strings.HasPrefix(r.URL.Path, "/api/") {
			// Browser requests must originate from this same HTTPS origin; native clients omit Origin.
			if origin := r.Header.Get("Origin"); origin != "" && origin != "https://"+r.Host && !(r.TLS == nil && origin == "http://"+r.Host) {
				write(w, 403, map[string]string{"error": "cross-origin request denied"})
				return
			}
			select {
			case slots <- struct{}{}:
				defer func() { <-slots }()
			default:
				write(w, 503, map[string]string{"error": "server busy; retry"})
				return
			}
		}
		mux.ServeHTTP(w, r)
	})
}
func env(k, d string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return d
}
func main() {
	path := env("DAYOS_DB", "/var/lib/dayos/dayos.db")
	b, e := os.ReadFile(env("DAYOS_TOKEN_FILE", "/etc/dayos/tokens"))
	if e != nil {
		log.Fatal(e)
	}
	tokens := strings.Fields(string(b))
	if len(tokens) == 0 {
		log.Fatal("no tokens")
	}
	for _, t := range tokens {
		if len(t) < 32 {
			log.Fatal("tokens must be at least 32 characters")
		}
	}
	db, e := openDB(path)
	if e != nil {
		log.Fatal(e)
	}
	defer db.close()
	s := &service{db: db, tokens: tokens}
	addr := env("DAYOS_ADDR", "127.0.0.1:8000")
	cert, key := os.Getenv("DAYOS_TLS_CERT"), os.Getenv("DAYOS_TLS_KEY")
	if (cert == "") != (key == "") {
		log.Fatal("Both TLS certificate and key are required")
	}
	if cert == "" || key == "" {
		host, _, e := net.SplitHostPort(addr)
		if e != nil || (host != "127.0.0.1" && host != "::1") {
			log.Fatal("TLS required for non-loopback listener")
		}
	}
	server := &http.Server{Addr: addr, Handler: s.handler(), ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 15 * time.Second, WriteTimeout: 30 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 16 << 10, TLSConfig: &tls.Config{MinVersion: tls.VersionTLS12}}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer stop()
	s.tick = newTickConnector(s, os.Getenv("DAYOS_TICKTICK_TOKEN_FILE"))
	s.tick.allowPublish = os.Getenv("DAYOS_TICKTICK_ALLOW_PUBLISH") == "1"
	var tickWG sync.WaitGroup
	tickWG.Add(1)
	go func() { defer tickWG.Done(); s.tick.run(ctx) }()
	defer func() { stop(); tickWG.Wait() }()
	shutdownDone := make(chan struct{})
	go func() {
		defer close(shutdownDone)
		<-ctx.Done()
		c, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if err := server.Shutdown(c); err != nil {
			server.Close()
		}
	}()
	log.Printf("DayOS listening on %s", addr)
	if cert != "" && key != "" {
		e = server.ListenAndServeTLS(cert, key)
	} else {
		e = server.ListenAndServe()
	}
	failed := e != nil && !errors.Is(e, http.ErrServerClosed)
	if failed {
		log.Printf("server: %v", e)
		stop()
	}
	<-shutdownDone
	if failed {
		tickWG.Wait()
		db.close()
		os.Exit(1)
	}
}
