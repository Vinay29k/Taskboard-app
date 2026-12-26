{{/* Image tag: values.image.tag, or the chart's appVersion if empty */}}
{{- define "taskboard.imageTag" -}}
{{- .Values.image.tag | default .Chart.AppVersion -}}
{{- end }}

{{/* Labels on every object (metadata only, not selectors) */}}
{{- define "taskboard.labels" -}}
app.kubernetes.io/part-of: taskboard
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end }}

{{/* Selector labels: IMMUTABLE on Deployments/StatefulSets, keep them minimal and stable */}}
{{- define "taskboard.appSelector" -}}
app.kubernetes.io/name: taskboard
{{- end }}

{{- define "taskboard.postgresSelector" -}}
app.kubernetes.io/name: {{ .Values.postgres.name }}
{{- end }}