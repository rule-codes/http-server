package main

import (
	"encoding/hex"
	"io"
	"net/http"
	"strings"
)

func encoded(s string) string { return hex.EncodeToString([]byte(s)) }

func main() {
	http.ListenAndServe("127.0.0.1:8081", http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(r.Body)
		if err != nil {
			w.Header().Set("Connection", "close")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		lines := []string{"garden", encoded(r.Method), encoded(r.RequestURI), encoded(string(body))}
		if r.Host != "" {
			lines = append(lines, encoded("host")+" "+encoded(r.Host))
		}
		for name, values := range r.Header {
			for _, value := range values {
				lines = append(lines, encoded(name)+" "+encoded(value))
			}
		}
		io.WriteString(w, strings.Join(lines, "\n"))
	}))
}
