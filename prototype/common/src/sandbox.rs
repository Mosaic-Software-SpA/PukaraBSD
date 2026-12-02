// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! `pledge(2)` and `unveil(2)` on OpenBSD. On any other system the calls do
//! nothing and say so, which lets the prototypes be tested on Linux; a caller
//! must never report itself as confined when `Confined::No` came back.

use std::io;

/// Whether the call confined the process.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Confined {
    Yes,
    /// Not OpenBSD: nothing was enforced.
    No,
}

#[cfg(target_os = "openbsd")]
mod sys {
    use std::ffi::CString;
    use std::io;
    use std::os::raw::{c_char, c_int};

    extern "C" {
        fn pledge(promises: *const c_char, execpromises: *const c_char) -> c_int;
        fn unveil(path: *const c_char, permissions: *const c_char) -> c_int;
    }

    fn cstring(text: &str) -> io::Result<CString> {
        CString::new(text).map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "NUL in argument"))
    }

    pub fn do_pledge(promises: &str, execpromises: Option<&str>) -> io::Result<()> {
        let promises = cstring(promises)?;
        let execpromises = execpromises.map(cstring).transpose()?;
        // SAFETY: both pointers are NUL-terminated strings that live until the
        // call returns, or null, which pledge(2) defines as "leave unchanged".
        let rc = unsafe {
            pledge(
                promises.as_ptr(),
                execpromises.as_ref().map_or(std::ptr::null(), |c| c.as_ptr()),
            )
        };
        if rc == 0 { Ok(()) } else { Err(io::Error::last_os_error()) }
    }

    pub fn do_unveil(path: Option<(&str, &str)>) -> io::Result<()> {
        let pair = match path {
            Some((p, perms)) => Some((cstring(p)?, cstring(perms)?)),
            None => None,
        };
        // SAFETY: as above; two null pointers lock the unveil list.
        let rc = unsafe {
            match &pair {
                Some((p, perms)) => unveil(p.as_ptr(), perms.as_ptr()),
                None => unveil(std::ptr::null(), std::ptr::null()),
            }
        };
        if rc == 0 { Ok(()) } else { Err(io::Error::last_os_error()) }
    }
}

/// Restricts the process to `promises`; `execpromises` applies after exec.
pub fn pledge(promises: &str, execpromises: Option<&str>) -> io::Result<Confined> {
    #[cfg(target_os = "openbsd")]
    {
        sys::do_pledge(promises, execpromises)?;
        Ok(Confined::Yes)
    }
    #[cfg(not(target_os = "openbsd"))]
    {
        let _ = (promises, execpromises);
        Ok(Confined::No)
    }
}

/// Makes `path` visible with `permissions` ("r", "w", "x", "c").
pub fn unveil(path: &str, permissions: &str) -> io::Result<Confined> {
    #[cfg(target_os = "openbsd")]
    {
        sys::do_unveil(Some((path, permissions)))?;
        Ok(Confined::Yes)
    }
    #[cfg(not(target_os = "openbsd"))]
    {
        let _ = (path, permissions);
        Ok(Confined::No)
    }
}

/// Ends the unveil list: no later call can add a path.
pub fn unveil_lock() -> io::Result<Confined> {
    #[cfg(target_os = "openbsd")]
    {
        sys::do_unveil(None)?;
        Ok(Confined::Yes)
    }
    #[cfg(not(target_os = "openbsd"))]
    {
        Ok(Confined::No)
    }
}

/// For error messages.
pub fn describe(result: &io::Result<Confined>) -> String {
    match result {
        Ok(Confined::Yes) => "confined".to_string(),
        Ok(Confined::No) => "NOT confined (pledge and unveil exist only on OpenBSD)".to_string(),
        Err(e) => format!("confinement failed: {e}"),
    }
}
