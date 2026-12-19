{{- define "agent-claude.name" -}}
{{- printf "%s-%s" .Values.agent .Values.instance | lower | replace "_" "-" | trunc 52 | trimSuffix "-" -}}
{{- end -}}

{{- define "agent-claude.labels" -}}
app.kubernetes.io/name: agent-claude
app.kubernetes.io/instance: {{ include "agent-claude.name" . }}
agents.adsdworld/agent: {{ .Values.agent | trunc 63 | trimSuffix "-" | quote }}
agents.adsdworld/instance: {{ .Values.instance | quote }}
{{- end -}}

{{- define "agent-claude.selector" -}}
app.kubernetes.io/name: agent-claude
app.kubernetes.io/instance: {{ include "agent-claude.name" . }}
{{- end -}}

{{- define "agent-claude.configName" -}}
{{- if .Values.config.existingConfigMap -}}
{{- .Values.config.existingConfigMap -}}
{{- else -}}
{{- printf "%s-config" (include "agent-claude.name" .) -}}
{{- end -}}
{{- end -}}

{{- define "agent-claude.secretName" -}}
{{- printf "%s-secret" (include "agent-claude.name" .) -}}
{{- end -}}

{{- define "agent-claude.hasSecret" -}}
{{- if or .Values.claude.tokens .Values.claude.apiKey .Values.secretEnv .Values.backup.enabled -}}true{{- end -}}
{{- end -}}

{{- define "agent-claude.backupBranch" -}}
{{- default (printf "%s/%s" .Values.agent .Values.instance) .Values.backup.branch -}}
{{- end -}}

{{- define "agent-claude.browserName" -}}
{{- printf "%s-browser" (include "agent-claude.name" .) -}}
{{- end -}}

{{- define "agent-claude.a2aName" -}}
{{- printf "%s-a2a" (include "agent-claude.name" .) -}}
{{- end -}}

{{/* Security context of the containers that run the agent image: no root, no capability. */}}
{{- define "agent-claude.agentSecurityContext" -}}
runAsNonRoot: true
runAsUser: {{ .Values.securityContext.runAsUser }}
runAsGroup: {{ .Values.securityContext.runAsGroup }}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: {{ .Values.securityContext.readOnlyRootFilesystem }}
capabilities:
  drop:
    - ALL
{{- end }}
