---
name: clinical-trial-ipd-sim
description: Simulate longitudinal synthetic clinical trial IPD from a protocol for early statistical programming before eCRFs, SAP or observed outcomes exist. Review ambiguities, build patient event graphs, request paired test cases and prepare role-specific agent inputs with executable derivations and change-impact analysis. Optionally use authorized historical trials. Supports retrospective reconstruction from posted results. Excludes trial power and operating-characteristic simulations.
---

# Stage 1 · Protocol to synthetic patient histories

Start here for a prospective trial, even if its protocol already has an NCT ID.
For a request to reproduce posted results and export CRFs or ODM, use the
[retrospective workflow](retrospective.md) instead. That path has its own inputs,
examples and validation. Do not run it as a prerequisite.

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

Deliver the study specification, R rules, scenario and assumption registers,
study graph, separate patient nodes and typed edges, provisional event tables,
coverage and manifest. Give the statistician the ambiguity register and case
comparisons. Keep these, latent states and test expectations separate from
programmer-facing records. The output is a development fixture. Final eCRF
mapping, vendor formatting, SDTM, ADaM and reporting belong downstream.
A form change alone should leave these clinical histories untouched.
