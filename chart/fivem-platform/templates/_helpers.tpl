{{- define "fivem-platform.labels" -}}
app.kubernetes.io/name: {{ .name }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
app.kubernetes.io/part-of: fivem-fleet
{{- end -}}

{{/* A password from the existing Secret, else from the values, else a random one. */}}
{{- define "fivem-platform.password" -}}
{{- $secret := lookup "v1" "Secret" .root.Release.Namespace .secret | default dict -}}
{{- $stored := get (get $secret "data" | default dict) .key -}}
{{- if $stored -}}{{ $stored }}{{- else -}}{{ .value | default (randAlphaNum 32) | b64enc }}{{- end -}}
{{- end -}}

{{- define "fivem-platform.volumeClaim" -}}
- metadata:
    name: data
  spec:
    accessModes: [ReadWriteOnce]
    {{- with .storageClass }}
    storageClassName: {{ . }}
    {{- end }}
    resources:
      requests:
        storage: {{ .size }}
{{- end -}}
