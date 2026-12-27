---
name: clinical-trial-ipd-sim
description: Simulate longitudinal synthetic clinical trial IPD from a protocol for early statistical programming before eCRFs, SAP or observed outcomes exist. Generate traceable patient event graphs and targeted test cases, optionally informed by authorized historical trials. Also supports retrospective reconstruction from posted results. Use for clinical patient journeys, not trial power or operating-characteristic simulations.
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
5. Run the study, reconstruct key decisions from exported records, inspect
   patient paths and verify coverage. Preserve the source, seed and versioned
   bundle. Report gaps, missing sources, failed checks and what was simulated
   versus observed. Simulated paths illustrate assumptions. They cannot validate
   causal claims or establish treatment effects.

## Handoff

Deliver the study specification, R rules, scenario and assumption registers,
study graph, separate patient nodes and typed edges, provisional event tables,
coverage and manifest. Keep latent states and test expectations separate from
programmer-facing records. The output is a development fixture. Final eCRF
mapping, vendor formatting, SDTM, ADaM and reporting belong downstream.
A form change alone should leave these clinical histories untouched.
