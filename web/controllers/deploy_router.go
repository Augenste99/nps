package controllers

import (
	"crypto/hmac"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"net/http"
	"strconv"
	"strings"
	"time"

	npsversion "ehang.io/nps/lib/version"
	"ehang.io/nps/server"
)

//go:embed deploy_router.sh
var routerScriptTemplate string

func renderRouterScript(base, code string) string {
	claim := ""
	if base != "" && code != "" {
		claim = base + "/deploy/" + code + "/claim"
	}
	sum := sha256.Sum256([]byte(code))
	ref := ""
	if claim != "" {
		ref = hex.EncodeToString(sum[:12])
	}
	return strings.NewReplacer(
		"__CLAIM_URL__", escapeShellDoubleQuoted(claim),
		"__DEPLOY_REF__", ref,
		"__REPO__", npsversion.GitHubRepository,
		"__VERSION__", escapeShellDoubleQuoted(npsversion.ProductVersion()),
	).Replace(routerScriptTemplate)
}

// A short-lived receipt confirms this claim only, even after the final use.
// Never send the VKey back or grant a general client lookup by numeric ID.
func routerStatusTicket(id int, expires int64) string {
	key, err := deployCodeEncryptionKey()
	if err != nil {
		return ""
	}
	payload := strconv.Itoa(id) + "." + strconv.FormatInt(expires, 10)
	mac := hmac.New(sha256.New, key)
	mac.Write([]byte("router-status:" + payload))
	return payload + "." + hex.EncodeToString(mac.Sum(nil))
}

func serveRouterStatus(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	r.Body = http.MaxBytesReader(w, r.Body, 512)
	ticket := r.PostFormValue("ticket")
	parts := strings.Split(ticket, ".")
	if !deployCodeEnabled() || len(parts) != 3 {
		http.NotFound(w, r)
		return
	}
	id, idErr := strconv.Atoi(parts[0])
	exp, expErr := strconv.ParseInt(parts[1], 10, 64)
	if idErr != nil || expErr != nil || id <= 0 || exp <= time.Now().Unix() ||
		!hmac.Equal([]byte(ticket), []byte(routerStatusTicket(id, exp))) {
		http.NotFound(w, r)
		return
	}
	if server.Bridge != nil && server.Bridge.IsClientConnected(id) {
		w.Write([]byte("online"))
	} else {
		w.Write([]byte("pending"))
	}
}
