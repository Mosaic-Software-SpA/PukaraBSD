// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! `pukara-broker`: counted approvals for typed operations, in the smallest
//! form that is still honest about what it checks. See `README.md` in this
//! directory for the protocol and for what the prototype does not do.

#![forbid(unsafe_code)]

pub mod broker;
pub mod ops;
pub mod run;
pub mod server;
pub mod text;
