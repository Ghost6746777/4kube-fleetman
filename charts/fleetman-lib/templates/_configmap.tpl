{{/*
Modèle de ConfigMap, créé seulement si configMap.enabled vaut true.
Son nom est <composant>-config. Le contenu passe par tpl :
on peut donc y utiliser des valeurs comme .Release.Namespace.
*/}}
{{- define "fleetman-lib.configmap" -}}
{{- if .Values.configMap.enabled }}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "fleetman-lib.name" . }}-config
  labels:
    {{- include "fleetman-lib.labels" . | nindent 4 }}
data:
  {{- range $file, $content := .Values.configMap.data }}
  {{ $file }}: |
    {{- tpl $content $ | nindent 4 }}
  {{- end }}
{{- end }}
{{- end -}}
