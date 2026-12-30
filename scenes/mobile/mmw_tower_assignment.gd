# SPDX-License-Identifier: MIT
extends RefCounted
## MMW Paradise Regained. Role keys m1/m2/r1/r2 are D1/D2/D3/D4.
## The first tower is relative south. A dark first wing exchanges the two
## DPS pairs between the side towers; neither spawn order nor arena bearing
## changes the assignment. Each pair retains its spacing at the inner edge.

const DPS := ["m1", "m2", "r1", "r2"]
const OPPOSITE_STATION := {"m1": "r1", "m2": "r2", "r1": "m1", "r2": "m2"}

static func station(role: String, dark_first: bool) -> String:
	return OPPOSITE_STATION[role] if dark_first else role
