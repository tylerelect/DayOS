package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"
)

func main() {
	id := os.Getenv("TICKTICK_CLIENT_ID")
	secret := os.Getenv("TICKTICK_CLIENT_SECRET")
	if id == "" || secret == "" {
		log.Fatal("Set TICKTICK_CLIENT_ID and TICKTICK_CLIENT_SECRET in your environment (do not commit credentials)")
	}
	if len(os.Args) != 2 {
		log.Fatal("Usage: ticktick-auth /path/to/new-token-file")
	}
	redirect := "http://127.0.0.1:8765/callback"
	stateBytes := make([]byte, 32)
	if _, e := rand.Read(stateBytes); e != nil {
		log.Fatal(e)
	}
	state := hex.EncodeToString(stateBytes)
	codes := make(chan string, 1)
	mux := http.NewServeMux()
	mux.HandleFunc("GET /callback", func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		if len(q.Get("code")) > 8192 || subtle.ConstantTimeCompare([]byte(q.Get("state")), []byte(state)) != 1 || q.Get("code") == "" {
			http.Error(w, "Invalid OAuth response", 400)
			return
		}
		select {
		case codes <- q.Get("code"):
		default:
		}
		w.Header().Set("Cache-Control", "no-store")
		fmt.Fprintln(w, "Authorization received. Return to the terminal.")
	})
	listener, e := net.Listen("tcp", "127.0.0.1:8765")
	if e != nil {
		log.Fatal(e)
	}
	server := &http.Server{Handler: mux, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 10 * time.Second, MaxHeaderBytes: 16 << 10}
	go server.Serve(listener)
	defer server.Close()
	scope := "tasks:read"
	if os.Getenv("TICKTICK_ALLOW_CREATE") == "1" {
		scope += " tasks:write"
	}
	params := url.Values{"client_id": {id}, "scope": {scope}, "state": {state}, "redirect_uri": {redirect}, "response_type": {"code"}}
	fmt.Println("Register this exact redirect URI:", redirect)
	fmt.Println("Open on this same computer:", "https://ticktick.com/oauth/authorize?"+params.Encode())
	var code string
	select {
	case code = <-codes:
	case <-time.After(5 * time.Minute):
		log.Fatal("Authorization expired")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	form := url.Values{"grant_type": {"authorization_code"}, "code": {code}, "redirect_uri": {redirect}, "scope": {scope}}
	req, e := http.NewRequestWithContext(ctx, http.MethodPost, "https://ticktick.com/oauth/token", strings.NewReader(form.Encode()))
	if e != nil {
		log.Fatal(e)
	}
	req.SetBasicAuth(id, secret)
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.Proxy = nil
	transport.MaxResponseHeaderBytes = 64 << 10
	client := http.Client{Transport: transport, Timeout: 30 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, e := client.Do(req)
	if e != nil {
		log.Fatal("Token exchange connection failed")
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		log.Fatalf("Token exchange HTTP %d", resp.StatusCode)
	}
	var result struct {
		AccessToken string `json:"access_token"`
	}
	data, e := io.ReadAll(io.LimitReader(resp.Body, (1<<20)+1))
	if e != nil || len(data) > 1<<20 || json.Unmarshal(data, &result) != nil || result.AccessToken == "" || len(result.AccessToken) > 8192 || strings.ContainsAny(result.AccessToken, "\r\n") {
		log.Fatal("No access token returned")
	}
	file, e := os.OpenFile(os.Args[1], os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if e != nil {
		log.Fatal(e)
	}
	writer := bufio.NewWriter(file)
	_, e = fmt.Fprintln(writer, result.AccessToken)
	if e == nil {
		e = writer.Flush()
	}
	if e == nil {
		e = file.Sync()
	}
	ce := file.Close()
	if e != nil || ce != nil {
		os.Remove(os.Args[1])
		log.Fatal("Token file could not be saved")
	}
	fmt.Println("Token written to", os.Args[1], "with mode 0600. Transfer it securely; never paste it into a chat.")
}
