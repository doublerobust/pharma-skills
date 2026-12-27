# TRACE-01 · Fictional protocol, version 1.0

For software tests only. All values, thresholds, interventions and scenarios are invented.
They have no clinical authority.

## P1 Population and schedule

Simulate 100 participants in one cohort. Obtain a reference ANC (10^9/L) on
day 0 and administer one fictional unit on day 1. Everyone returns on day 15
for a pre-dose ANC. No missed visits or withdrawal in this exercise.

## P2 Dose decisions

If ANC is at least 1.0, give the second dose that day. Use one unit if on time
and 0.75 units after a hold. Otherwise record a low-count episode and withhold
the dose. Recheck every three days while held. If still below 1.0 on day 21,
stop permanently. No more checks after dosing or stopping. Use a single
episode per person and record resolution at the first documented recovery.
A stop alone does not establish resolution.

## P3 Analysis questions

At day 28 derive whether dose two was received by day 21. Check the first
hold, restart day, reduced dose and open episodes. How a continuing episode
enters a safety table is pending the SAP.

## M1 Simulation assumptions, outside the protocol

Use a positive floor of 0.01. Reference ANC has a normal distribution with
mean 3.5 and SD 0.8 before flooring. After the first dose the conditional
mean is 1.5 plus 0.4 times the difference between reference ANC and 3.5,
with residual SD 0.7. Each recheck adds a normal increment with mean 0.55
and SD 0.35. These are working assumptions, with no causal exposure estimate.
ANC is measured without extra error. All participants receive dose one, so
there is no support for estimating what would happen without that dose.
