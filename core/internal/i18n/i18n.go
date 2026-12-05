// Package i18n localizes the daemon's and CLI's user-visible strings.
// English is the source language and every key below is the English
// text itself; other languages are overrides, mirroring the Quickshell
// UI (Common/I18n.qml + translations/<lang>.json, where en.json is empty
// for the same reason). Spanish, Portuguese, and Simplified Chinese ship today. The locale is
// resolved once at startup from DMAIL_LANG, then LC_ALL / LC_MESSAGES /
// LANG, and is narrowed to the base language, so pt_BR and pt_PT both
// land on the "pt" table (its wording is Brazilian Portuguese).
package i18n

import (
	"os"
	"strings"
)

var lang = detectFrom(os.Getenv)

// T returns the translation of the English source string s for the
// process locale, or s itself when no override exists.
func T(s string) string { return tFor(lang, s) }

func tFor(lang, s string) string {
	if m, ok := overrides[lang]; ok {
		if t, ok := m[s]; ok {
			return t
		}
	}
	return s
}

func detectFrom(getenv func(string) string) string {
	for _, key := range []string{"DMAIL_LANG", "LC_ALL", "LC_MESSAGES", "LANG"} {
		v := getenv(key)
		if v == "" {
			continue
		}
		// "es_MX.UTF-8" / "es-419" / "es@valencia" → "es"
		v = strings.FieldsFunc(v, func(r rune) bool {
			return r == '_' || r == '-' || r == '.' || r == '@'
		})[0]
		return strings.ToLower(v)
	}
	return "en"
}

var overrides = map[string]map[string]string{
	"es": {
		// daemon: notification action buttons
		"Mark read":   "Marcar leído",
		"Archive":     "Archivar",
		"Trash":       "Borrar",
		"Snooze":      "Posponer",
		"Open in web": "Abrir en web",

		// daemon: notification texts
		"Dux Mail: operation failed":                                              "Dux Mail: operación fallida",
		"Dux Mail: account needs re-authentication":                               "Dux Mail: cuenta requiere re-autenticación",
		"Use the key button in Settings → Accounts, or run: dmail account reauth": "Usa el botón de llave en Ajustes → Cuentas, o ejecuta: dmail account reauth",
		"Snoozed thread woke up":                                                  "Pospuesto despertó",

		// oauth: browser callback page
		"Authorization denied. You can close this tab.":                      "Autorización denegada. Puedes cerrar esta pestaña.",
		"Account authorized. You can close this tab and return to Dux Mail.": "Cuenta autorizada. Puedes cerrar esta pestaña y volver a Dux Mail.",

		// cli: account management
		"Note:":                                               "Nota:",
		"Password (or app password): ":                        "Contraseña (o app password): ",
		"Testing the IMAP connection…":                        "Probando conexión IMAP…",
		"Google OAuth client saved.":                          "Cliente OAuth de Google guardado.",
		"Microsoft OAuth client saved.":                       "Cliente OAuth de Microsoft guardado.",
		"Account %s updated (%s).\n":                          "Cuenta %s actualizada (%s).\n",
		"Account %s added (%s).\n":                            "Cuenta %s añadida (%s).\n",
		"Account %s re-authorized (%s).\n":                    "Cuenta %s re-autorizada (%s).\n",
		"Opening the browser to authorize the account…":       "Abriendo el navegador para autorizar la cuenta…",
		"Account removed (the remote mailbox is untouched).":  "Cuenta eliminada (la bandeja remota queda intacta).",
		"Account re-authenticated.":                           "Cuenta re-autenticada.",
		"Daemon reloaded.":                                    "Daemon recargado.",
		"(Daemon not running; changes apply when it starts.)": "(Daemon no activo; los cambios aplican al arrancarlo.)",
		"Daemon restarted (dmail.service).":                   "Daemon reiniciado (dmail.service).",
		// cli: labels
		"me":                                    "yo",
		"Cancelled.":                            "Cancelado.",
		"[always synced]":                       "[siempre sincronizada]",
		"Label created: %s (%s)\n":              "Etiqueta creada: %s (%s)\n",
		"Label renamed: %s (%s)\n":              "Etiqueta renombrada: %s (%s)\n",
		"Label recolored: %s (%s)\n":            "Color de etiqueta cambiado: %s (%s)\n",
		"Label deleted: %s (mail untouched).\n": "Etiqueta eliminada: %s (el correo queda intacto).\n",
		"Label %s added to %d thread(s).\n":     "Etiqueta %s añadida a %d hilo(s).\n",
		"Label %s removed from %d thread(s).\n": "Etiqueta %s quitada de %d hilo(s).\n",
		"Delete label %q of %s? It is removed from every thread and cannot be undone; mail is not deleted. [y/N] ": "¿Eliminar la etiqueta %q de %s? Se quita de todos los hilos y no se puede deshacer; el correo no se borra. [y/N] ",
	},
	"pt": {
		// daemon: notification action buttons
		"Mark read":   "Marcar como lida",
		"Archive":     "Arquivar",
		"Trash":       "Lixeira",
		"Snooze":      "Adiar",
		"Open in web": "Abrir na web",

		// daemon: notification texts
		"Dux Mail: operation failed":                                              "Dux Mail: falha na operação",
		"Dux Mail: account needs re-authentication":                               "Dux Mail: a conta precisa ser reautenticada",
		"Use the key button in Settings → Accounts, or run: dmail account reauth": "Use o botão de chave em Configurações → Contas, ou execute: dmail account reauth",
		"Snoozed thread woke up":                                                  "Conversa adiada voltou",

		// oauth: browser callback page
		"Authorization denied. You can close this tab.":                      "Autorização negada. Você pode fechar esta aba.",
		"Account authorized. You can close this tab and return to Dux Mail.": "Conta autorizada. Você pode fechar esta aba e voltar ao Dux Mail.",

		// cli: account management
		"Note:":                                               "Observação:",
		"Password (or app password): ":                        "Senha (ou senha de app): ",
		"Testing the IMAP connection…":                        "Testando a conexão IMAP…",
		"Google OAuth client saved.":                          "Cliente OAuth do Google salvo.",
		"Microsoft OAuth client saved.":                       "Cliente OAuth da Microsoft salvo.",
		"Account %s updated (%s).\n":                          "Conta %s atualizada (%s).\n",
		"Account %s added (%s).\n":                            "Conta %s adicionada (%s).\n",
		"Account %s re-authorized (%s).\n":                    "Conta %s reautorizada (%s).\n",
		"Opening the browser to authorize the account…":       "Abrindo o navegador para autorizar a conta…",
		"Account removed (the remote mailbox is untouched).":  "Conta removida (a caixa de correio remota não foi alterada).",
		"Account re-authenticated.":                           "Conta reautenticada.",
		"Daemon reloaded.":                                    "Daemon recarregado.",
		"(Daemon not running; changes apply when it starts.)": "(Daemon não está em execução; as alterações valem quando ele iniciar.)",
		"Daemon restarted (dmail.service).":                   "Daemon reiniciado (dmail.service).",
		// cli: labels
		"me":                                    "eu",
		"Cancelled.":                            "Cancelado.",
		"[always synced]":                       "[sempre sincronizada]",
		"Label created: %s (%s)\n":              "Marcador criado: %s (%s)\n",
		"Label renamed: %s (%s)\n":              "Marcador renomeado: %s (%s)\n",
		"Label recolored: %s (%s)\n":            "Cor do marcador alterada: %s (%s)\n",
		"Label deleted: %s (mail untouched).\n": "Marcador excluído: %s (os e-mails não foram alterados).\n",
		"Label %s added to %d thread(s).\n":     "Marcador %s adicionado a %d conversa(s).\n",
		"Label %s removed from %d thread(s).\n": "Marcador %s removido de %d conversa(s).\n",
		"Delete label %q of %s? It is removed from every thread and cannot be undone; mail is not deleted. [y/N] ": "Excluir o marcador %q de %s? Ele é removido de todas as conversas e não pode ser desfeito; os e-mails não são apagados. [y/N] ",
	},
	"zh": {
		// daemon: notification action buttons
		"Mark read":   "标记为已读",
		"Archive":     "归档",
		"Trash":       "删除",
		"Snooze":      "延后",
		"Open in web": "在网页中打开",

		// daemon: notification texts
		"Dux Mail: operation failed":                                              "Dux Mail: 操作失败",
		"Dux Mail: account needs re-authentication":                               "Dux Mail: 账户需要重新认证",
		"Use the key button in Settings → Accounts, or run: dmail account reauth": "打开“设置 → 账户”并点击钥匙图标按钮，或运行：dmail account reauth",
		"Snoozed thread woke up":                                                  "已延后的会话已恢复显示",

		// oauth: browser callback page
		"Authorization denied. You can close this tab.":                      "授权被拒绝。你可以关闭此标签页。",
		"Account authorized. You can close this tab and return to Dux Mail.": "账户已授权。你可以关闭此标签页并返回 Dux Mail。",

		// cli: account management
		"Note:":                                               "注意：",
		"Password (or app password): ":                        "密码（或应用专用密码）：",
		"Testing the IMAP connection…":                        "正在测试 IMAP 连接…",
		"Google OAuth client saved.":                          "Google OAuth 客户端已保存。",
		"Microsoft OAuth client saved.":                       "Microsoft OAuth 客户端已保存。",
		"Account %s updated (%s).\n":                          "账户 %s 已更新（%s）。\n",
		"Account %s added (%s).\n":                            "账户 %s 已添加（%s）。\n",
		"Account %s re-authorized (%s).\n":                    "账户 %s 已重新授权（%s）。\n",
		"Opening the browser to authorize the account…":       "正在打开浏览器以授权账户…",
		"Account removed (the remote mailbox is untouched).":  "账户已移除（远程邮箱不受影响）。",
		"Account re-authenticated.":                           "账户已重新认证。",
		"Daemon reloaded.":                                    "守护进程已重新加载。",
		"(Daemon not running; changes apply when it starts.)": "（守护进程未运行；更改将在其启动时生效。）",
		"Daemon restarted (dmail.service).":                   "守护进程已重启（dmail.service）。",
		// cli: labels
		"me":                                    "我",
		"Cancelled.":                            "已取消。",
		"[always synced]":                       "[始终同步]",
		"Label created: %s (%s)\n":              "标签已创建：%s（%s）\n",
		"Label renamed: %s (%s)\n":              "标签已重命名：%s（%s）\n",
		"Label recolored: %s (%s)\n":            "标签颜色已更改：%s（%s）\n",
		"Label deleted: %s (mail untouched).\n": "标签已删除：%s（邮件不受影响）。\n",
		"Label %s added to %d thread(s).\n":     "标签 %s 已添加到 %d 个会话。\n",
		"Label %s removed from %d thread(s).\n": "标签 %s 已从 %d 个会话中移除。\n",
		"Delete label %q of %s? It is removed from every thread and cannot be undone; mail is not deleted. [y/N] ": "删除标签 %q（账户 %s）？它将从所有会话中移除且无法撤销；邮件不会被删除。[y/N] ",
	},
}
