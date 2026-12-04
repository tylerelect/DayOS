package main

import (
	"context"
	"crypto/subtle"
	"crypto/tls"
	"embed"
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
	mux.HandleFunc("POST /api/mac-analysis", s.macHandler)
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
			if errors.Is(e, errLegacyWorkload) || errors.Is(e,errKindChange) || errors.Is(e,errMergedRecord) {
				write(w, 400, map[string]string{"error": e.Error()})
				return
			}
			if errors.Is(e, errStudyBooking) {
				write(w, 400, map[string]string{"error": "Study booking no longer available or project changed; review the queued draft."})
				return
			}
			if errors.Is(e, errMacState) {
				write(w, 400, map[string]string{"error": "Mac analysis requests must use the analysis API"})
				return
			}
			if errors.Is(e, errDuplicateMutation) {
				write(w, 409, map[string]string{"error": "mutation ID already used"})
				return
			}
			if errors.Is(e, errPurged) {
				write(w, 409, map[string]string{"error": "record was permanently removed"})
				return
			}
			log.Print(e)
			write(w, 500, map[string]string{"error": "database failure"})
			return
		}
		write(w, 200, v)
	})
	mux.HandleFunc("POST /api/sync/purge", func(w http.ResponseWriter, r *http.Request) {
		var v struct {
			ID        string `json:"id"`
			Expected  int64  `json:"expected"`
			Before    string `json:"before,omitempty"`
			Completed bool   `json:"completed,omitempty"`
		}
		if !read(w, r, &v) {
			return
		}
		if !idPattern.MatchString(v.ID) || v.Expected <= 0 {
			write(w, 400, map[string]string{"error": "invalid purge request"})
			return
		}
		history := r.Header.Get("DayOS-History")
		if history == "" {
			write(w, http.StatusPreconditionRequired, map[string]string{"error": "workspace history required"})
			return
		}
		res, err := s.purgeBefore(v.ID, v.Expected, history, v.Before, v.Completed)
		if writeHistoryMismatch(w, err) {
			return
		}
		if err != nil {
			switch {
			case errors.Is(err, errMissing):
				write(w, 404, map[string]string{"error": "not found"})
			case errors.Is(err, errPurgeStale), errors.Is(err, errPurgeBlocked), errors.Is(err, errPurged):
				write(w, 409, map[string]string{"error": err.Error()})
			default:
				log.Print(err)
				write(w, 500, map[string]string{"error": "database failure"})
			}
			return
		}
		write(w, 200, res)
	})
	mux.HandleFunc("POST /api/sync/compact", func(w http.ResponseWriter, r *http.Request) {
		var v struct {
			Confirm bool `json:"confirm"`
		}
		if !read(w, r, &v) {
			return
		}
		if !v.Confirm || r.Header.Get("DayOS-History") == "" {
			write(w, 400, map[string]string{"error": "confirmation and workspace history required"})
			return
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		if err := s.checkHistory(r.Header.Get("DayOS-History")); err != nil {
			if !writeHistoryMismatch(w, err) {
				write(w, 500, map[string]string{"error": "history check failed"})
			}
			return
		}
		// VACUUM preserves records and sync metadata; never prune tombstones or receipts.
		for _, query := range []string{"VACUUM", "PRAGMA wal_checkpoint(TRUNCATE)"} {
			if _, err := s.db.query(query); err != nil {
				write(w, 500, map[string]string{"error": "compaction failed"})
				return
			}
		}
		_, history, err := s.history()
		if err != nil {
			write(w, 500, map[string]string{"error": "history check failed"})
			return
		}
		write(w, 200, map[string]string{"history": history})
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
			if errors.Is(e, errLegacyWorkload) || errors.Is(e,errKindChange) || errors.Is(e,errMergedRecord) || errors.Is(e,errStudyBooking) { write(w, 400, map[string]string{"error": e.Error()}); return }
			if errors.Is(e, errMacState) {
				write(w, 400, map[string]string{"error": "Mac analysis requests must use the analysis API"})
				return
			}
			if errors.Is(e, errMissing) {
				write(w, 404, map[string]string{"error": "not found"})
			} else if errors.Is(e, errPurged) {
				write(w, 409, map[string]string{"error": "record was permanently removed"})
			} else {
				log.Print(e)
				write(w, 500, map[string]string{"error": "database failure"})
			}
			return
		}
		write(w, 200, res)
	})
	mux.HandleFunc("GET /", func(w http.ResponseWriter, r *http.Request) {
		name := map[string]string{"/": "index.html", "/app.js": "app.js", "/recurrence.js": "recurrence.js", "/project-planning.js": "project-planning.js", "/ocr.js": "ocr.js", "/style.css": "style.css"}[r.URL.Path]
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
		contentType := map[string]string{"index.html": "text/html; charset=utf-8", "app.js": "text/javascript; charset=utf-8", "recurrence.js": "text/javascript; charset=utf-8", "project-planning.js": "text/javascript; charset=utf-8", "ocr.js": "text/javascript; charset=utf-8", "style.css": "text/css; charset=utf-8"}[name]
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
