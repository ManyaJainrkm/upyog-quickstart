{{- define "probe" -}}
{{- if .context -}}
httpGet: { path: /{{ .context }}/health, port: 8080 }
{{- else -}}
tcpSocket: { port: 8080 }
{{- end -}}
{{- end -}}
