---
title: Rings and approvals
description: "How rings scope a policy, how a Mac joins a ring, and how approving a version for one ring works."
---

A ring is the rollout stage a policy applies to, such as open, engineering or
restricted. Rings belong to one environment, so a policy never reaches a Mac in
another environment.

Each policy belongs to one ring. That ring is what the rollouts and the
compliance view group by.

## Joining a ring

A Mac joins a ring in one of two ways.

- **Jamf smart group.** When a Mac's smart group name matches a ring name or
slug, the hourly Jamf Pro inventory sync places it in that ring. A manual
assignment always wins, so the sync never moves a Mac an admin placed by hand.
- **Manual assignment.** On the device page, choose a ring. The control plane
marks the source as manual and keeps it until someone changes it.

If the smart group that placed a Mac disappears and the assignment came from
Jamf, the Mac leaves the ring at the next sync.

## Approving a version per ring

Each policy has a global approved version. A ring approval overrides it for the
Macs in that ring, so a pilot ring can hold an older build while another ring
takes the new one.

A ring without its own approval follows the global approved version, and so
does a Mac that has not joined a ring yet. Approving
a ring records the version, the admin and the time in the policy history.

## What the Mac installs

Before a check, the agent asks the control plane which ring it belongs to and
which catalog to use. The control plane answers with a signed catalog that
carries the approved versions for that ring, and the agent verifies it with the
`catalog_pq_public_key` from the managed profile.

The published catalog is served from the app hostname. The API hostname answers
`/v1` routes only, so a catalog URL built from it would not load.

The agent uses the profile `catalog_url` when the control plane cannot answer,
so a Mac that has not checked in, or has no control plane token, keeps working.
