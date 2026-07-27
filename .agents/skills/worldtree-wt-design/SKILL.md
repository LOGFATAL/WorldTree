---
name: worldtree-wt-design
description: Design, revise, and freeze one WorldTree WT item in a fresh Codex task with bounded evidence, explicit user
  confirmation, configuration and shared-worktree protection, authoritative planning maintenance, and a concise
  implementation handoff. Use whenever Codex is asked to start, continue, review, revise, or freeze the design of a
  WT-xxx item.
---

# WorldTree WT Design

Design one WT item with the smallest evidence set that can support a defensible frozen contract. Leave implementation,
runtime validation, staging, commit, and push to the implementation task.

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

Invoking a skill does not create a Codex task. Before repository discovery or Serena use:

1. Determine whether the current conversation already contains another WT design, implementation, or substantial
   repository tool history.
2. If it does, stop without reading or editing the repository and tell the user to invoke this skill in a new task.
3. Proceed only when the current task is fresh for the requested WT, or the user explicitly accepts the context cost.
4. Create a new Codex task only when the user explicitly asks to create one.

The long-lived design task may choose priorities and start work, but each WT's detailed design belongs in a fresh task.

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

Present at most three to five questions per round. Every question must:

- affect player behavior, ownership, persistence, configuration, public API, data loss, or implementation scope;
- cite the concrete evidence or conflict that makes a decision necessary;
- explain options and tradeoffs in ordinary language before specialized terminology;
- identify a recommended option when evidence supports one.

Move confirmed answers into a concise decision list and do not repeat their full explanation in later rounds.

The user may explicitly authorize autonomous decisions. Even then, stop and surface newly discovered changes to save
data, configuration, public APIs, data-loss behavior, or existing frozen contracts.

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

Avoid repeating one rule in the summary, body, test matrix, and freeze statement. Keep simple WT designs small; expand
the matrix only when risk and blast radius justify it.

## 6. Enforce The Freeze Gate

Freeze only when all conditions hold:

1. The document reports zero open questions.
2. The user explicitly confirms the final conclusions or explicitly authorizes autonomous decisions.
3. The second-consumer check is complete.
4. Relevant on-disk state has been rechecked and introduces no new conflict.
5. Configuration, persistence, public APIs, ownership, failure behavior, and non-goals are unambiguous where relevant.

Use these planning statuses consistently:

- `待设计`: not reviewed.
- `设计草案`: under discussion or has open questions.
- `未开始`: frozen and ready for implementation.
- `进行中`: implementation has started.
- `已完成`: implementation and required validation are closed.

A frozen design never marks its WT `已完成`. Keep independently implementable sub-items as separate planning rows.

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

End with one concise implementation handoff containing:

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

Do not copy the full design into the handoff. Do not create, interrupt, or message an implementation task unless the user
explicitly asks. Report the owned files changed and that they remain uncommitted, then stop without starting another WT.

## Escalate Instead Of Guessing

Stop and report when:

- the planning table blocks the requested WT or contradicts the requested order;
- current runtime evidence conflicts with an existing frozen owner or invariant;
- the design would require unapproved configuration edits;
- a decision would overwrite another WT's authority instead of creating a successor;
- concurrent edits prevent a precise merge of owned documents;
- the user has not confirmed a behaviorally meaningful final decision.

Do not hide an unresolved decision in vague language, compatibility code, an implementation note, or a future TODO.
