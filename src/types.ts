export type Status = "busy" | "waiting" | "idle" | "shell" | "dead" | "unknown";

export interface Session {
  pid: number;
  sessionId: string;
  name: string;
  cwd: string;
  status: Status;
  /** ms epoch since the current status began */
  statusSince: number;
  startedAt: number;
  /** cmux */
  workspaceId?: string;
  workspaceName?: string;
  surfaceId?: string;
  surfaceName?: string;
  /** transcript */
  transcriptPath?: string;
  model?: string;
  contextTokens?: number;
  contextMax?: number;
  lastPrompt?: string;
  currentTool?: string;
  currentToolDetail?: string;
  currentToolSince?: number;
  pendingTool: boolean;
}
