package controllers

import (
	_ "embed"
	"strings"
)

//go:embed deploy_router.sh
var routerScriptTemplate string

func renderRouterScript(base, code string) string {
	claim := ""
	if base != "" && code != "" {
		claim = base + "/deploy/" + code + "/claim"
	}
	return strings.ReplaceAll(routerScriptTemplate, "__CLAIM_URL__", escapeShellDoubleQuoted(claim))
}
