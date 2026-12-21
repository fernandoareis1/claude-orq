// Reads the end of a Claude Code transcript (.jsonl) to find:
//  - the context size: the last main-thread assistant message's usage
//    (input + cache_read + cache_creation), as in claudectl
//  - the model
//  - the last prompt (Claude Code writes a `last-prompt` entry)
//  - the tool currently running (`call-started` with no tool_result yet)
import { openSync, readSync, closeSync, statSync } from "node:fs";

export interface TranscriptInfo {
  model?: string;
  contextTokens?: number;
  lastPrompt?: string;
  currentTool?: string;
  currentToolDetail?: string;
  currentToolSince?: number;
  pendingTool: boolean;
}

const cache = new Map<string, { mtime: number; size: number; info: TranscriptInfo }>();

function readTail(path: string, size: number, bytes: number): string {
  const start = Math.max(0, size - bytes);
  const len = size - start;
  const buf = Buffer.alloc(len);
  const fd = openSync(path, "r");
  try {
    readSync(fd, buf, 0, len, start);
  } finally {
    closeSync(fd);
  }
  let text = buf.toString("utf8");
  if (start > 0) text = text.slice(text.indexOf("\n") + 1); // drop the partial first line
  return text;
}

function toolDetail(name: string, input: any): string | undefined {
  if (!input || typeof input !== "object") return undefined;
  const v =
    input.description ??
    input.command ??
    input.file_path ??
    input.pattern ??
    input.query ??
    input.url ??
    input.prompt;
  return typeof v === "string" ? v.replace(/\s+/g, " ").slice(0, 200) : undefined;
}

function parse(text: string, info: TranscriptInfo): { foundUsage: boolean; foundPrompt: boolean } {
  const lines = text.split("\n");
  const resulted = new Set<string>();
  let foundUsage = info.contextTokens !== undefined;
  let foundPrompt = info.lastPrompt !== undefined;
  let foundTool = false;

  for (let i = lines.length - 1; i >= 0; i--) {
    const line = lines[i];
    if (!line) continue;
    // cheap pre-filter before JSON.parse
    if (
      !line.includes('"assistant"') &&
      !line.includes('"last-prompt"') &&
      !line.includes('"call-started"') &&
      !line.includes("tool_result")
    )
      continue;
    let d: any;
    try {
      d = JSON.parse(line);
    } catch {
      continue;
    }

    if (d.type === "user" && Array.isArray(d.message?.content)) {
      for (const c of d.message.content) if (c?.type === "tool_result" && c.tool_use_id) resulted.add(c.tool_use_id);
    } else if (d.type === "call-started" && !foundTool) {
      foundTool = true;
      info.currentTool = d.name;
      info.currentToolDetail = toolDetail(d.name, d.input);
      info.currentToolSince = d.timestamp ? Date.parse(d.timestamp) : undefined;
      info.pendingTool = !resulted.has(d.toolUseId);
    } else if (d.type === "last-prompt" && !foundPrompt && typeof d.lastPrompt === "string") {
      foundPrompt = true;
      info.lastPrompt = d.lastPrompt.replace(/\s+/g, " ").trim();
    } else if (d.type === "assistant" && !foundUsage && !d.isSidechain && d.message?.usage) {
      const u = d.message.usage;
      const tokens = (u.input_tokens ?? 0) + (u.cache_read_input_tokens ?? 0) + (u.cache_creation_input_tokens ?? 0);
      if (tokens > 0) {
        foundUsage = true;
        info.contextTokens = tokens;
        info.model = d.message.model;
      }
    }
    if (foundUsage && foundPrompt && foundTool) break;
  }
  return { foundUsage, foundPrompt };
}

export function readTranscript(path: string): TranscriptInfo | undefined {
  let st;
  try {
    st = statSync(path);
  } catch {
    return undefined;
  }
  const hit = cache.get(path);
  if (hit && hit.mtime === st.mtimeMs && hit.size === st.size) return hit.info;

  const info: TranscriptInfo = { pendingTool: false };
  // Try a small tail first; widen if usage or prompt were not found.
  for (const bytes of [256 * 1024, 2 * 1024 * 1024, 16 * 1024 * 1024]) {
    const r = parse(readTail(path, st.size, bytes), info);
    if ((r.foundUsage && r.foundPrompt) || bytes >= st.size) break;
  }
  cache.set(path, { mtime: st.mtimeMs, size: st.size, info });
  return info;
}
