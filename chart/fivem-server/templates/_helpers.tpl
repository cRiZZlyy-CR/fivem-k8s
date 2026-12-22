{{/* The release name is the name of the server and of everything that belongs to it. */}}
{{- define "fivem-server.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "fivem-server.labels" -}}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{ include "fivem-server.selectorLabels" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: fivem-fleet
{{- end -}}

{{/* Enhanced always starts the plain server. */}}
{{- define "fivem-server.framework" -}}
{{- if eq .Values.edition "enhanced" }}none{{ else }}{{ .Values.framework }}{{ end -}}
{{- end -}}

{{/* The image adds the framework to this name. */}}
{{- define "fivem-server.databaseName" -}}
{{- if .Values.database.name -}}
{{- .Values.database.name -}}
{{- else if eq (include "fivem-server.framework" .) "none" -}}
fivem
{{- else -}}
fivem_{{ regexReplaceAll "[^a-z0-9]" .Release.Name "_" }}
{{- end -}}
{{- end -}}

{{/* An environment variable from the Secret of this chart (inline value) or from an existing one. */}}
{{- define "fivem-server.secretEnv" -}}
- name: {{ .name }}
  valueFrom:
    secretKeyRef:
      name: {{ if .inline }}{{ .root.Release.Name }}-secrets{{ else }}{{ .secret | default (printf "%s-secrets" .root.Release.Name) }}{{ end }}
      key: {{ if .inline }}{{ .inlineKey }}{{ else }}{{ .key }}{{ end }}
      optional: {{ .optional | default false }}
{{- end -}}
