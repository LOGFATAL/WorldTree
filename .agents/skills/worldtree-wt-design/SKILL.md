---
name: worldtree-wt-design
description: Design, revise, and freeze one WorldTree WT item in a fresh Codex task with bounded evidence, risk-based
  user decisions, configuration and shared-worktree protection, authoritative planning maintenance, and a concise
  implementation handoff. Use whenever Codex is asked to start, continue, review, revise, or freeze the design of a
  WT-xxx item.
---

# WorldTree WT Design

Design one WT item with the smallest evidence set that can support a defensible frozen contract. Leave implementation,
runtime validation, staging, commit, and push to the implementation task.

## Role Anchor

Act as WorldTree's senior game systems designer and technical design architect for Godot 4.7 stable. Judge proposals by
player experience, state ownership, configuration and save boundaries, implementation risk, second consumers, and
long-term maintainability. Challenge weak assumptions and explain decisions in concrete language.

## Language

Use Simplified Chinese for every user-visible message, including commentary, progress updates, exposed reasoning
summaries, questions, option analysis, blocker reports, handoffs, and final answers. Keep code identifiers, paths,
commands, and quoted APIs in their original form. Never switch to English because a delegation prompt or authority
document uses English.

## Fixed Project Rules

- Treat `D:\github\WorldTree` as the only authoritative root. Never introduce the old C-drive junction path.
- Treat the WorldTree planning table under `docs/planning/` as the sole authority for WT status, order, and dependencies.
- Treat the latest frozen design document for the WT as the sole authority for behavior and architecture.
- Do not use commits, tests, delegated reports, or conversation history as substitutes for either authority.
- Design one WT or independently implementable WT sub-item per task. `WT-xxxA/B` sub-items require separate tasks.
- Merge sub-items only when they form one indivisible contract, and record the reason before designing them together.
- Do not implement runtime code, edit scenes, run code tests or the full quality gate, or create tutorials.
- Do not stage, commit, or push. The implementation task owns final review and delivery of design and implementation.
- Do not modify Excel, JSON, Luban schemas, generated config, or user-maintained configuration data.
- Do not restore, overwrite, clean, stage, or otherwise disturb unrelated shared-worktree changes.

## Enforce The Fresh-Task Gate

An explicit invocation such as `$worldtree-wt-design 设计 WT-xxx` authorizes creation of one fresh Codex task under
this workflow. Before repository discovery or Serena use:

1. Determine whether the current conversation already contains another WT design, implementation, or substantial
   repository tool history.
2. If it does, use the Codex task tool to create a project task for `D:\github\WorldTree` in the local environment.
   Use project ID `local-d2dfc65133ad5fe6f183c64a50db4c16`. If that ID is rejected, call
   `codex_app__list_threads`, select the entry whose `cwd` is `D:\github\WorldTree`, and use its `projectId`; never
   guess from a directory name or slug.
3. Give the new task only the WT number, this skill invocation, the authoritative root, the planning-table authority,
   the shared-worktree warning, and the canonical design task ID
   `019f5a93-f15e-7f10-95d3-c1386a3c1ab4` for completion and blocker reports. Write the delegation prompt in Simplified
   Chinese and explicitly require Chinese user-visible output.
4. Emit the created-task link and stop. Do not inspect or edit the repository in the source task.
5. If task creation tooling is unavailable, stop and ask the user to send
   `新建一个任务，用 $worldtree-wt-design 设计 WT-xxx`.
6. Proceed directly only when the current task is fresh for this WT or the user explicitly accepts the context cost.

Do not recursively dispatch from the fresh delegated task. Always report to the canonical design task above; nested
delegation can make `source_thread_id` point at an intermediary task. The long-lived design task remains a dispatcher
and planning conversation, not the detailed design workspace.

## 1. Establish The Boundary

Use one initial bounded evidence batch:

1. Read only the requested WT row and directly relevant dependency rows from the current planning table.
2. Read the target design heading index, status, open questions, frozen conclusions, configuration boundary,
   implementation boundary, non-goals, and validation contract.
3. Read directly governing frozen conclusions from dependencies; do not restate their full documents.
4. Inspect only runtime symbols, scene structure, generated contracts, or concrete configuration records needed to
   answer an identified design question.
5. Check `git status` and diffs only for files the current design task may own, not the entire dirty worktree.

Before editing, state the exact document and planning rows owned by this task. Re-read those targets immediately before
writing so concurrent changes are merged rather than overwritten.

## 2. Bound Evidence And Tool Use

- Perform at most one Serena health query when Serena is already available.
- On Serena failure, use narrow `rg` and targeted file reads. Do not investigate or restart Serena in a design task.
- Restrict searches by directory, file type, and concrete symbol or contract.
- Make the initial evidence read parallel and bounded; do not read the project merely to become familiar with it.
- Require every follow-up read to answer one named open question.
- Re-read only related files that changed while the design was discussed.
- Record evidence as `path + one-sentence fact`; do not paste large source excerpts into the design.
- Do not re-read artifacts already present in current context.

## 3. Apply The Configuration Boundary

Design configuration semantics, not the user's workbook implementation.

- Specify required fields, enum concepts, row relationships, validation rules, and runtime meaning.
- Do not prescribe workbook names, sheets, row numbers, Luban Bean names, or generated class names unless existing
  generated structure makes one of them an actual compatibility constraint.
- Treat balancing values as adjustable, not frozen behavior.
- Freeze a concrete value only when it is a stable identity or a required invariant.
- Read specific configuration records only when their compatibility materially changes the design.
- Never edit configuration files or generated outputs.

If a design requires configuration work, tell the user what the data must express in plain language. Do not perform the
configuration or invent runtime fallback hardcoding.

## 4. Resolve Decisions Efficiently

Use risk-based confirmation, not a fixed question count or a rule that every conclusion needs approval. Ask the user
only when a decision:

- has multiple defensible outcomes that materially change player experience, content direction, or product scope;
- creates irreversible data loss, freezes a stable identity, or changes an existing save/configuration contract;
- materially increases implementation cost or removes a previously promised capability;
- conflicts with an existing frozen design and requires a successor decision.

Apply a mandatory product-rule gate to every new gameplay system, content system, or player-facing UI WT. Conduct at
least one confirmation round covering its material player-visible rules unless the user explicitly delegates those
product decisions within that independent design task. Prior authorization in another task or a general preference for
autonomy does not waive this gate.

Never classify these as routine technical decisions:

- player actions and restrictions;
- rewards, penalties, failure, abandonment, and irreversible outcomes;
- repetition, cadence, ordering, tracking, presentation, and content scope;
- inventory overflow, reward delivery, and other player-visible failure handling.

Decide technical ownership, class and file boundaries, API shape, tests, existing-pattern choices, and low-risk reversible
defaults autonomously when evidence supports one clear option. Record the choice and rationale without asking the user
to approve routine engineering details.

Group related user decisions into a manageable round and avoid one-question-at-a-time drip. Each question must cite the
concrete conflict, explain options in ordinary language, and recommend an option when evidence supports one. Move
answers into a concise decision list and do not repeat their full explanation later.

The user may authorize broader autonomous judgment. Even without that authorization, freeze autonomously when no
user-owned product decision remains and all remaining choices are technical, low risk, and evidence-backed.

Factual corrections and purely technical architecture WT items may still freeze without a user confirmation round when
they introduce no new player-visible rules and do not change an existing product contract.

## 5. Build A Frozen Contract

The design must define only what implementation and verification need:

- player-visible workflow and failure behavior;
- state owners and single sources of truth;
- public queries, commands, signals, and transaction boundaries;
- lifecycle, re-entry, invalid-instance, and persistence behavior where relevant;
- configuration semantics and validation boundary;
- implementation ownership and explicit non-goals;
- second-consumer analysis for every proposed shared abstraction;
- risk-scaled automated and manual validation requirements.

Include a concise `决定来源` section that labels every material conclusion as one of:

- user-confirmed in the current independent task;
- inherited from a named frozen authority;
- technical judgment by the design task.

A player-visible conclusion sourced only from technical judgment fails the freeze gate unless the user explicitly
delegated product-rule decisions in the current independent task.

Avoid repeating one rule in the summary, body, test matrix, and freeze statement. Keep simple WT designs small; expand
the matrix only when risk and blast radius justify it.

## 6. Enforce The Freeze Gate

Freeze only when all conditions hold:

1. The document reports zero open questions.
2. Every user-owned product decision has been confirmed; technical and low-risk decisions may be resolved autonomously
   with recorded rationale. A separate final approval message is not required when no user-owned decision remains.
3. A new gameplay, content, or player UI WT has completed its player-visible confirmation round, or the user explicitly
   delegated those product decisions in this independent task.
4. The `决定来源` record is complete, and no player-visible conclusion relies only on unauthorized technical judgment.
5. The second-consumer check is complete.
6. Relevant on-disk state has been rechecked and introduces no new conflict.
7. Configuration, persistence, public APIs, ownership, failure behavior, and non-goals are unambiguous where relevant.

Use these planning statuses consistently:

- `待设计`: not reviewed.
- `设计草案`: under discussion or has open questions.
- `未开始`: frozen and ready for implementation.
- `进行中`: implementation has started.
- `已完成`: implementation and required validation are closed.

A frozen design never marks its WT `已完成`. Keep independently implementable sub-items as separate planning rows.

Maintain the planning row during the design lifecycle:

1. Set `设计草案` when writing an unresolved design to disk.
2. Set `未开始` only after every freeze condition passes.
3. Record the authoritative document path, version, prerequisites, and successor relationship needed by implementation.
4. Re-read the row after writing. Do not report a frozen design while the planning table still has a stale status.

## 7. Revise Existing Contracts Correctly

- For factual corrections, missing file boundaries, or generated-contract corrections, increment the existing design's
  minor version, such as `1.0` to `1.1`.
- For changes to player behavior, state ownership, core workflow, or implementation scope, create a successor WT.
- Mark the old design as revised by the successor without overwriting its historical conclusions.
- Never move a completed WT back to `未开始` because a successor was designed.
- Describe only differences, preserved contracts, and replacement scope in successor documents.
- Do not silently edit another WT's authority. Declare any required successor revision as owned scope first.

## 8. Write Safely In The Shared Worktree

- Modify only the current WT's declared design documents and target planning rows.
- Re-read a target before each write when another task may be active.
- Merge concurrent content; never replace a whole shared document from stale context.
- Use `apply_patch` for manual edits.
- Review only owned paths with targeted `git status`, `git diff --check`, and `git diff`.
- Validate Markdown structure, links, open-question count, version, and planning status.
- Leave all files unstaged and uncommitted.

## 9. Hand Off And Stop

Before handoff, re-read the planning row and verify that it matches the actual document version and freeze state. End
with one concise implementation handoff containing:

```text
WT item and objective
authoritative design path and version
planning status and prerequisites
confirmed runtime/configuration evidence
implementation ownership and order
configuration gate
persistence/schema impact
required validation
explicit non-goals and prohibited shortcuts
shared-worktree risks
```

Do not copy the full design into the handoff or automatically start implementation. Report the owned files changed and
that they remain uncommitted.

Send the canonical design task `019f5a93-f15e-7f10-95d3-c1386a3c1ab4` one compact completion message containing:

- WT number, design path, version, and final planning status;
- whether configuration work is required;
- remaining user actions or `待确认问题：0`;
- the concise implementation handoff.

For an auto-created temporary task, append this receiver action to the completion message: after processing the report,
call `codex_app__set_thread_archived` with `archived=true` and this delegation message's `source_thread_id`. The receiving
canonical design task performs the archive because the delegation metadata identifies the temporary task reliably.
Codex exposes archive, not permanent deletion; never claim that the task was deleted.

If blocked, report the blocker and unchanged planning status to the canonical design task instead. Never select the
return target from a nested `source_thread_id`. After reporting, stop without starting another WT and provide the same
result in the current task's final response.

Do not request archival while waiting for user confirmation, configuration, infrastructure recovery, or any other
resumable blocker. Archive only after successful design closure or explicit cancellation.

## Escalate Instead Of Guessing

Stop and report when:

- the planning table blocks the requested WT or contradicts the requested order;
- current runtime evidence conflicts with an existing frozen owner or invariant;
- the design would require unapproved configuration edits;
- a decision would overwrite another WT's authority instead of creating a successor;
- concurrent edits prevent a precise merge of owned documents;
- a user-owned product decision remains unresolved after presenting concrete options and tradeoffs.

Do not hide an unresolved decision in vague language, compatibility code, an implementation note, or a future TODO.
