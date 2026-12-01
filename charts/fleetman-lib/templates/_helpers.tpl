{{/*
Nom du composant : nameOverride s'il est défini, sinon le nom du chart.
*/}}
{{- define "fleetman-lib.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Labels utilisés pour sélectionner les Pods (ne doivent jamais changer).
*/}}
{{- define "fleetman-lib.selectorLabels" -}}
app.kubernetes.io/name: {{ include "fleetman-lib.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
Labels communs posés sur toutes les ressources.
*/}}
{{- define "fleetman-lib.labels" -}}
{{ include "fleetman-lib.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.image.tag | quote }}
app.kubernetes.io/part-of: fleetman
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end -}}
