// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! `pukara-egress`: a default-deny forwarding proxy that is one cell's only
//! way out (plan 26, decision R; second audit, finding 15). See `README.md`
//! for what it does and, at more length, for what it does not do.

pub mod addr;
pub mod allow;
pub mod cli;
pub mod limits;
pub mod proxy;
pub mod request;
pub mod tools;
