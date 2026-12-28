---
name: clinical-trial-ipd-sim
description: Simulate synthetic clinical trial IPD for early statistical programming, fit a longitudinal DAG to authorized historical and pooled blinded data, replay database locks and identify dependencies for review. Build patient event graphs, resolve protocol ambiguities and generate paired test cases, role-specific agent handoffs and optional yamaa specifications with independent QC. Supports retrospective reconstruction from posted results. Excludes power and operating-characteristic simulations.
---

# Stage 1 · Protocol to synthetic patient histories

Start here for a prospective trial, even if its protocol already has an NCT ID.
For a request to reproduce posted results and export CRFs or ODM, use the
[retrospective workflow](retrospective.md) instead. That path has its own inputs,
examples and validation. Do not run it as a prerequisite.

## Learn from historical trials or blinded data cuts

For fitting, diagnostics, DAG revision or replay, use the [learning workflow](stage1/learning/guide.md).
Run its fictional example when no approved data view exists. Keep records and fitted
objects local. Never request participant rows in chat or pass them to a worker.
Start with a single observable process and the study's actual eligibility rules.
Distinguish events, observation and reporting. Compare a fixed graph and conditional
alternatives on separate subjects, freeze the candidates and score the next interval
before updating. Report the assumptions that failed, competing explanations,
uncertainty, data limitations and the decision required. Treat structural changes
as proposals. Only apply a reviewed decision. Preserve the source DAG, endpoint
logic, blinding and forced scenario tests.

## Prospectively simulate a study

1. Read the supplied protocol and amendments. Record the version, population,
   randomization, calendar, scheduled and conditional assessments, treatment
   rules, follow-up, intercurrent events and endpoint definitions. Record source
   sections and conflicting or missing information. Without an actual protocol,
   offer a clearly fictional demonstration or request the missing study details.
   Never require posted results, completed forms, a registry entry or a final SAP.
   Start the [ambiguity review](stage1/review.md) before coding. Compare clauses
   that can apply together and look for cases no clause covers. For a review-only
   request, return the prioritized questions, source evidence and discriminating
   examples without building a full cohort.
2. Build a study folder outside the skill using the
   [implementation guide](stage1/guide.md) and [worked study](examples/prospective/protocol.md).
   The agent reads the protocol and writes the study-specific R rules. Replace
   example rules and assumptions with the study's own. For oncology calendar cuts,
   stratification and competing events, see [KEYNOTE-189](examples/keynote189/README.md).
   Map each requirement
   to a rule, a test case or a documented gap. Keep unknown analysis decisions
   open. Label design assumptions, clinical hypotheses and fitted estimates separately.
3. If approved historical data are supplied, follow the
   [historical learning guide](stage1/history.md). Otherwise simulate from documented
   assumptions. Do not seek actual patient data to complete a protocol-only run.
4. Generate an unforced cohort and separate named test cases. Force eligible
   upstream states only. Derive downstream consequences using the same rules.
   Include boundaries, competing outcomes, missing assessments and negative
   expectations where applicable. Treat impossible scenarios as conflicts.
   For disputed analysis rules, replay the same observable history under each
   reading. Keep open questions and provisional choices visible even when tests
   pass. Turn each clarification into a regression case specific to that study.
5. Run the study, reconstruct key decisions from exported records, inspect
   patient paths and verify coverage. Preserve the source, seed and versioned
   bundle. Report gaps, missing sources, failed checks and what was simulated
   versus observed. Simulated paths illustrate assumptions. They cannot validate
   causal claims or establish treatment effects.

## Handoff

For automated programming, downstream agents, constrained case requests or
impact analysis, follow the [agent handoff guide](stage1/handoff.md). Build
the clinical dictionary and analysis rules from the study's own evidence.
Validate each released cut against independent expectations. Give a worker
only its designated role and cut in an isolated workspace. Keep descriptive
scenario IDs, future records and QC answers private.

For yamaa, follow the [project and independent QC workflow](stage1/yamaa/guide.md).
Export one sealed programming cut. Review the translation and decision status
before using the provisional datasets. Freeze the project before a separate
reviewer opens the matching QC cut. The working adapter covers synthetic
KEYNOTE-189. For another study replace its mappings and decision logic first.

For R Consortium Pilot 7 integration or measuring when a programming
error becomes detectable, use the [KN189 replay](stage1/pilot7/guide.md).
Keep the source summaries empty. Distinguish the upstream candidate, the
dated-death experiment and the independently checked endpoint program.
Release only a reviewed development handoff for the requested cut.

Deliver the study specification, R rules, scenario and assumption registers,
study graph, separate patient nodes and typed edges, provisional event tables,
coverage and manifest. Give the statistician the ambiguity register and case
comparisons. Keep these, latent states and test expectations separate from
programmer-facing records. The output is a development fixture. Final eCRF
mapping, vendor formatting, SDTM, ADaM and reporting belong downstream.
A form change alone should leave these clinical histories untouched.
