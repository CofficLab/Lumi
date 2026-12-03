# Voice and routines — post-English feature plan (December 3, 2026)

Status: **proposal, not implemented**. This document records the verified
research that motivated the plan, the gap analysis against the current Lumi
source, and the proposed slices. Nothing here changes existing packages.

## 1. Research context (verified 2026-12-03)

Four comparable projects were verified directly against their repositories
(READMEs, LICENSE files, GitHub API). Summary:

| Project | License | Verified highlights | Usable? |
|---|---|---|---|
| OTTO (ottoappmac/otto) | **None found** | Self-managing agents (creates its own tools/schedules from conversation), MLX local inference, schedules + triggers, Seatbelt sandbox | **Design reference only — no license means no code reuse** |
| Nanobot (HKUDS/nanobot) | MIT | ~4k-line Python agent core, long-term memory, 15+ chat integrations, scheduled tasks | Patterns only (Python) |
| Nod (n8n-io/nod) | Apache-2.0 | Approval-before-action UX, own browser/computer environment, schedules | UX patterns; its hosted connection service + telemetry-by-default are anti-patterns for Lumi's offline goal |
| Nativ (Neywa-Labs/nativ) | MIT | Swift/SwiftUI + MLX-VLM, voice dictation, model library with fit warnings, "routines" (scheduled prompts with per-task kits/MCP/tools/skills), extension platform | **Closest legal + technical reference** (MIT, Swift, MLX) |
| goose (block/goose) | Apache-2.0 | General agent, tool-execution layer | Reference |
| Letta (letta-ai/letta) | Apache-2.0 | Memory architecture (development now in `letta-code`) | Reading only |

Conclusion: no verified capability forces a rebuild. Lumi already ships the
hard parts (MCP client/server via KitMCP, tool jobs with approval states,
PluginMemory, PluginBrowser, PluginComputerUse, PluginSkill, PluginGoalTask,
25 providers including PluginLLMProviderMLX). The two genuine gaps are
**voice** and **scheduled work**.

## 2. Gap analysis against current source

Verified by inspection (2026-12-03, `main` at `c5df2eabe`):

- **Voice/speech: absent.** The only `AVAudioEngine` usage in the repository is
  `PluginWhiteNoise`'s ambient noise generator. No `SFSpeechRecognizer`, no
  `AVSpeechSynthesizer`, no dictation or text-to-speech anywhere.
- **Scheduler/triggers: absent.** `docs/agent-tool-job-operations.md` describes
  per-turn tool job scheduling (parallelism limits, barriers, cancellation) —
  that is intra-conversation execution, not time- or event-driven work.
  Greps for cron/reminder/trigger infrastructure across `Packages/` return
  nothing meaningful beyond test timers.
- **Approval layer: present but informal.** `ToolJob` already has a
  `waitingForUser` state and risk-gated serial execution for side-effect
  tools. What is missing relative to Nod's model: a consolidated audit trail
  and a reviewable approval history surface.

## 3. Proposed slices

Each slice is independent, plugin-shaped, and sequenced **after** the English
milestone's PR stack is reviewed and merged. All follow existing patterns:
per-package `Support/PluginLocalization.swift`, English source keys with
zh-Hans/zh-Hant/zh-HK/zh-TW catalog values, and the ToolJob execution model.

### Slice A — Routines (scheduled prompts) — highest value first

Nativ's "routines" pattern: a saved prompt that runs on a schedule with a
specific kit of MCP servers, tools, and skills.

- New package `PluginRoutines`: routine model (prompt, schedule, tool
  allowlist, target conversation), a scheduler service, and run history.
- Scheduler engine: start with `DispatchSourceTimer`/`NSBackgroundActivityScheduler`
  style in-process scheduling; cron-expression parsing only if needed.
- Execution: a routine run creates a new agent turn in a dedicated
  conversation using the existing AgentLoop + ToolManager pipeline, so approval
  states and tool jobs apply unchanged.
- Missed-run policy: Lumi runs on a personal Mac; document explicitly that
  routines fire only while the app is running (same limitation Nod documents).
- UI: routines list/editor in settings, run history with results.
- Localization: all visible strings through the established pattern from day one.

### Slice B — Voice (dictation + speech output)

- Dictation: `SFSpeechRecognizer` with on-device recognition where available;
  push-to-talk in the composer first (no always-on listening).
- Speech output: optional `AVSpeechSynthesizer` read-out of assistant messages,
  off by default.
- Privacy posture matches the goal: no audio leaves the Mac; document which
  recognition modes are on-device vs server-backed and default to on-device.
- New package `PluginVoice` so it stays out of the core composer path.

### Slice C — Approval audit hardening (small, borrowable from Nod's model)

- Persist every approval decision (tool, risk level, decision, timestamp) and
  add a reviewable "activity log" surface.
- Purely additive to the existing `waitingForUser` ToolJob flow.
- Status: implemented on `personal/approval-audit` — `ApprovalAuditStore`
  (own `approval_audit.sqlite`, 500-record retention) records every decision
  made through `executeAuthorized` / `rejectAuthorized` in both
  `DefaultToolManagerProviding` (FactoryLumi/FactoryLumiACP path) and
  PluginToolManager's `ToolManager` (plugin path); a fourth "Approval Audit"
  mode in the Tools settings master–detail lists recent decisions with
  tool, decision, risk level, timestamp, and conversation. Verified:
  PluginToolManager 102 tests and ProviderToolManager 59 tests pass,
  `check-localization-keys.py` OK (package + full repo), tool-failure-strings
  pass, FactoryLumi + FactoryLumiACP build green.

## 4. License hygiene

- Patterns and UX ideas are freely borrowable; **code** only from MIT
  (Nativ, Nanobot) or Apache-2.0 (Nod, goose, Letta) sources, with attribution
  preserved.
- **No code from OTTO under any circumstance** (no license = all rights
  reserved). Its self-managing-agent idea is worth revisiting as a design
  exercise later, implemented from scratch.
- Lumi remains GPLv3; incorporated MIT/Apache code keeps its notices.

## 5. Sequencing and success criteria

1. English milestone: PR stack (#4, #7–#23) reviewed and merged bottom-up;
   PR #3 verified on-device on the M4.
2. Slice A (routines), then B (voice), then C (approval audit) — each as its
   own focused draft PR with package tests and localization gates green.
3. Success for A: a routine fires while the app runs, produces a real agent
   turn with tool use, and appears in run history — verified on the M4.
4. Success for B: dictation inserts text into the composer via an on-device
   recognizer, and TTS reads a reply, both without network audio egress.

Open questions for Ankit: preferred routine cadence UI (natural language like
"every morning" vs explicit time picker), and whether dictation should use
Apple's server-backed recognition as a fallback or on-device only.
