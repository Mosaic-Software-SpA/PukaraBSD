// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Tests of the whole store. They live inside the crate so that the helper
//! that plants a hand-written manifest (`plant`) exists in test builds only.
//! Every test works in a directory of its own below the temporary directory.

use crate::limits::{Options, CHUNK_SIZE};
use crate::manifest::{self, Entry, MAGIC};
use crate::restore::{check_parent, restore, verify};
use crate::store::{Object, Store};
use crate::take::{record_snapshot, take, TakeReport};
use crate::{cli, Kind};
use pukara_common::journal::{self, Journal};
use pukara_common::{hex, sha256};
use std::collections::{BTreeMap, BTreeSet};
use std::ffi::{OsStr, OsString};
use std::fs::{self, File, OpenOptions, Permissions};
use std::io::Write;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::os::unix::fs::{symlink, MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::time::{Duration, UNIX_EPOCH};

/// One test's playground: `dir/store`, `dir/ws` and room beside them.
struct Bed {
    dir: PathBuf,
    store: PathBuf,
    ws: PathBuf,
}

fn bed(name: &str) -> Bed {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let n = NEXT.fetch_add(1, Ordering::SeqCst);
    let dir = std::env::temp_dir().join(format!("pukara-snap-{}-{}-{}", name, std::process::id(), n));
    remove(&dir);
    fs::create_dir_all(dir.join("ws")).unwrap();
    Bed { store: dir.join("store"), ws: dir.join("ws"), dir }
}

impl Drop for Bed {
    fn drop(&mut self) {
        if !std::thread::panicking() {
            remove(&self.dir);
        }
    }
}

/// Removes a tree even if it holds directories without write permission.
fn remove(dir: &Path) {
    fn unlock(dir: &Path) {
        let _ = fs::set_permissions(dir, Permissions::from_mode(0o700));
        if let Ok(listing) = fs::read_dir(dir) {
            for entry in listing.flatten() {
                if entry.file_type().map(|t| t.is_dir()).unwrap_or(false) {
                    unlock(&entry.path());
                }
            }
        }
    }
    if fs::symlink_metadata(dir).is_ok() {
        unlock(dir);
        let _ = fs::remove_dir_all(dir);
    }
}

fn put(path: &Path, data: &[u8], mode: u32) {
    fs::write(path, data).unwrap();
    fs::set_permissions(path, Permissions::from_mode(mode)).unwrap();
}

/// Bytes that do not repeat from chunk to chunk.
fn noise(len: usize, seed: u32) -> Vec<u8> {
    let mut state = seed.wrapping_mul(2654435761).wrapping_add(12345);
    (0..len)
        .map(|_| {
            state = state.wrapping_mul(1103515245).wrapping_add(12345);
            (state >> 16) as u8
        })
        .collect()
}

#[derive(Debug, PartialEq, Eq)]
enum Node {
    Dir(u32),
    File { mode: u32, mtime: i64, data: Vec<u8> },
    Link(Vec<u8>),
}

/// Everything below `root`, by path, without following a symlink.
fn scan(root: &Path) -> BTreeMap<Vec<u8>, Node> {
    fn visit(dir: &Path, prefix: &[u8], out: &mut BTreeMap<Vec<u8>, Node>) {
        for entry in fs::read_dir(dir).unwrap() {
            let entry = entry.unwrap();
            let mut rel = prefix.to_vec();
            if !rel.is_empty() {
                rel.push(b'/');
            }
            rel.extend_from_slice(entry.file_name().as_bytes());
            let path = entry.path();
            let meta = fs::symlink_metadata(&path).unwrap();
            if meta.file_type().is_symlink() {
                out.insert(rel, Node::Link(fs::read_link(&path).unwrap().into_os_string().into_vec()));
            } else if meta.is_dir() {
                out.insert(rel.clone(), Node::Dir(meta.mode() & 0o7777));
                visit(&path, &rel, out);
            } else {
                let data = fs::read(&path).unwrap();
                out.insert(rel, Node::File { mode: meta.mode() & 0o7777, mtime: meta.mtime(), data });
            }
        }
    }
    let mut out = BTreeMap::new();
    visit(root, b"", &mut out);
    out
}

/// The files below `STORE/CELL/chunks` or `.../manifests`.
fn objects(bed: &Bed, cell: &str, kind: &str) -> Vec<PathBuf> {
    let mut found = Vec::new();
    let Ok(fans) = fs::read_dir(bed.store.join(cell).join(kind)) else {
        return found;
    };
    for fan in fans {
        for object in fs::read_dir(fan.unwrap().path()).unwrap() {
            found.push(object.unwrap().path());
        }
    }
    found.sort();
    found
}

fn snap(bed: &Bed, cell: &str) -> TakeReport {
    take(&bed.store, cell, &bed.ws, "test", &Options::default()).unwrap()
}

/// TEST ONLY. Puts a manifest written by hand into the store of `cell` and
/// names it in the index, as if `take` had made it. `text` is everything
/// after the first line.
fn plant(bed: &Bed, cell: &str, text: &str) -> String {
    plant_raw(bed, cell, &format!("{MAGIC}\n{text}"))
}

fn plant_raw(bed: &Bed, cell: &str, text: &str) -> String {
    let store = Store::locate(&bed.store, cell).unwrap();
    store.create().unwrap();
    let id = sha256::digest(text.as_bytes());
    store.put(Object::Manifest, &id, text.as_bytes(), &mut BTreeSet::new()).unwrap();
    let (mut index, _) = Journal::open(&store.index_path()).unwrap();
    record_snapshot(&mut index, "written by hand", &TakeReport { id, ..TakeReport::default() }).unwrap();
    hex(&id)
}

#[test]
fn a_varied_tree_comes_back_as_it_was() {
    let bed = bed("roundtrip");
    let ws = &bed.ws;
    fs::create_dir_all(ws.join("a/b/c")).unwrap();
    put(&ws.join("a/b/c/deep.txt"), b"deep down\n", 0o640);
    put(&ws.join("empty"), b"", 0o644);
    put(&ws.join("exact"), &noise(CHUNK_SIZE, 1), 0o644);
    put(&ws.join("plus-one"), &noise(CHUNK_SIZE + 1, 2), 0o600);
    put(&ws.join("minus-one"), &noise(CHUNK_SIZE - 1, 3), 0o644);
    put(&ws.join("multi"), &noise(5 * CHUNK_SIZE + 12345, 4), 0o755);
    put(&ws.join("two-exact"), &noise(2 * CHUNK_SIZE, 5), 0o444);
    fs::create_dir(ws.join("empty-dir")).unwrap();
    fs::set_permissions(ws.join("empty-dir"), Permissions::from_mode(0o750)).unwrap();
    // Symlinks: to a file, to a directory, to nothing, to an absolute path.
    symlink("exact", ws.join("link-to-file")).unwrap();
    symlink("a/b", ws.join("link-to-dir")).unwrap();
    symlink("no/such/target", ws.join("dangling")).unwrap();
    symlink("/etc/passwd", ws.join("a/absolute")).unwrap();
    symlink("../..", ws.join("a/b/upwards")).unwrap();
    // Odd names.
    for name in ["with space", "new\nline", "tab\there", "ñandú-日本語", "-leading-dash", "--", "percent%41", "semi;colon=x", "back\\slash", "..."] {
        put(&ws.join(name), name.as_bytes(), 0o644);
    }
    fs::create_dir(ws.join("dir with\nnewline")).unwrap();
    put(&ws.join("dir with\nnewline/-rf"), b"inside", 0o644);
    // A name that is not UTF-8, where the file system takes one.
    let raw_name = OsString::from_vec(b"not-utf8-\xff\xfe".to_vec());
    let raw_stored = fs::write(ws.join(&raw_name), b"raw").is_ok();
    if !raw_stored {
        println!("note: this file system refuses file names that are not UTF-8; that part is skipped");
    }
    // A directory that cannot be written to, with content: the mode has to
    // be set after the content on restore.
    fs::create_dir(ws.join("locked")).unwrap();
    put(&ws.join("locked/inside"), b"read only", 0o400);
    fs::set_permissions(ws.join("locked"), Permissions::from_mode(0o555)).unwrap();
    let mtime = UNIX_EPOCH + Duration::from_secs(1_234_567_890);
    File::options().write(true).open(ws.join("empty")).unwrap().set_modified(mtime).unwrap();

    let report = snap(&bed, "a");
    let before = scan(ws);
    assert_eq!(report.files as usize, before.values().filter(|n| matches!(n, Node::File { .. })).count());
    assert_eq!(report.dirs, 6);
    assert_eq!(report.links, 5);
    assert_eq!(report.chunks, 1 + 2 + 1 + 6 + 2 + 1 + 10 + 1 + 1 + u64::from(raw_stored));

    let verified = verify(&bed.store, "a", &report.id_hex(), &Options::default()).unwrap();
    assert_eq!((verified.files, verified.dirs, verified.links, verified.bytes), (report.files, report.dirs, report.links, report.bytes));

    let target = bed.dir.join("restored");
    let restored = restore(&bed.store, "a", &report.id_hex(), &target, &Options::default()).unwrap();
    assert_eq!((restored.files, restored.dirs, restored.links, restored.bytes), (report.files, report.dirs, report.links, report.bytes));
    let after = scan(&target);
    assert_eq!(before, after);
    assert_eq!(after[&b"empty"[..]], Node::File { mode: 0o644, mtime: 1_234_567_890, data: Vec::new() });
    assert_eq!(after[&b"locked"[..]], Node::Dir(0o555));
    assert_eq!(after[&b"dangling"[..]], Node::Link(b"no/such/target".to_vec()));
    assert_eq!(after[&b"a/absolute"[..]], Node::Link(b"/etc/passwd".to_vec()));
    if raw_stored {
        assert!(after.contains_key(&b"not-utf8-\xff\xfe"[..]));
    }

    // A snapshot of the restored tree is the same snapshot.
    let again = take(&bed.store, "b", &target, "of the restored tree", &Options::default()).unwrap();
    assert_eq!(again.id, report.id);
}

#[test]
fn the_same_tree_gives_the_same_id_and_adds_no_chunks() {
    let bed = bed("deterministic");
    fs::create_dir_all(bed.ws.join("src/deep")).unwrap();
    for (i, name) in ["src/z", "src/a", "src/deep/m", "b", "A", "a"].iter().enumerate() {
        put(&bed.ws.join(name), &noise(1000 + i * 70_000, i as u32), 0o644);
    }
    symlink("src/a", bed.ws.join("link")).unwrap();

    let first = snap(&bed, "a");
    assert!(first.new_chunks > 0);
    let chunks = objects(&bed, "a", "chunks");
    let second = take(&bed.store, "a", &bed.ws, "another label", &Options::default()).unwrap();
    assert_eq!(second.id, first.id);
    assert_eq!(second.new_chunks, 0);
    assert_eq!(second.repaired, 0);
    assert_eq!(objects(&bed, "a", "chunks"), chunks);
    assert_eq!(objects(&bed, "a", "manifests").len(), 1);
    assert_eq!(TakeReport { new_chunks: first.new_chunks, ..second.clone() }, first);

    // Both are in the index, in order, under their labels.
    let store = Store::locate(&bed.store, "a").unwrap();
    let listed = store.snapshots().unwrap();
    assert_eq!(listed.len(), 2);
    assert_eq!((listed[0].seq, listed[0].label.as_str(), listed[0].new_chunks), (1, "test", first.new_chunks));
    assert_eq!((listed[1].seq, listed[1].label.as_str(), listed[1].new_chunks), (2, "another label", 0));
    assert_eq!(listed[0].id, listed[1].id);
    assert_eq!((listed[0].files, listed[0].dirs, listed[0].links, listed[0].bytes), (6, 2, 1, first.bytes));

    // One changed byte: another id, and only the chunk that holds it is new.
    let mut data = fs::read(bed.ws.join("src/deep/m")).unwrap();
    let last = data.len() - 1;
    data[last] ^= 1;
    fs::write(bed.ws.join("src/deep/m"), &data).unwrap();
    let third = snap(&bed, "a");
    assert_ne!(third.id, first.id);
    assert_eq!(third.new_chunks, 1);
    // A changed mode or a renamed file is another id with no new chunk.
    fs::set_permissions(bed.ws.join("b"), Permissions::from_mode(0o600)).unwrap();
    let fourth = snap(&bed, "a");
    assert_ne!(fourth.id, third.id);
    fs::rename(bed.ws.join("b"), bed.ws.join("c")).unwrap();
    let fifth = snap(&bed, "a");
    assert_ne!(fifth.id, fourth.id);
    assert_eq!((fourth.new_chunks, fifth.new_chunks), (0, 0));
    // The first snapshot is still whole.
    verify(&bed.store, "a", &first.id_hex(), &Options::default()).unwrap();
}

#[test]
fn chunks_are_shared_inside_a_cell_and_never_across_cells() {
    let bed = bed("dedup");
    let same = noise(3 * CHUNK_SIZE, 7);
    put(&bed.ws.join("one"), &same, 0o644);
    put(&bed.ws.join("two"), &same, 0o644);
    let mut repeats = noise(CHUNK_SIZE, 8);
    repeats.extend(noise(CHUNK_SIZE, 8));
    put(&bed.ws.join("repeats"), &repeats, 0o644);

    let a = snap(&bed, "a");
    assert_eq!(a.chunks, 8);
    assert_eq!(a.new_chunks, 4);
    assert_eq!(objects(&bed, "a", "chunks").len(), 4);

    // The same content in another cell is stored again, in full, in that
    // cell's own directory: no cell can tell what another one holds.
    let b = snap(&bed, "b");
    assert_eq!(b.id, a.id);
    assert_eq!(b.new_chunks, 4);
    let (chunks_a, chunks_b) = (objects(&bed, "a", "chunks"), objects(&bed, "b", "chunks"));
    assert_eq!(chunks_b.len(), 4);
    for (in_a, in_b) in chunks_a.iter().zip(&chunks_b) {
        assert_eq!(in_a.file_name(), in_b.file_name());
        assert_ne!(in_a, in_b);
        let (meta_a, meta_b) = (fs::metadata(in_a).unwrap(), fs::metadata(in_b).unwrap());
        assert_ne!(meta_a.ino(), meta_b.ino(), "a chunk file is shared between cells");
        assert_eq!(meta_a.nlink(), 1);
        assert_eq!(meta_a.mode() & 0o777, 0o400);
    }
    assert!(chunks_a.iter().all(|p| p.starts_with(bed.store.join("a"))));
    assert!(chunks_b.iter().all(|p| p.starts_with(bed.store.join("b"))));

    // Removing all of cell a's store leaves cell b whole.
    remove(&bed.store.join("a"));
    verify(&bed.store, "b", &b.id_hex(), &Options::default()).unwrap();
    let target = bed.dir.join("restored");
    restore(&bed.store, "b", &b.id_hex(), &target, &Options::default()).unwrap();
    assert_eq!(scan(&target), scan(&bed.ws));
    // And a snapshot of one cell cannot be asked for under another's name.
    let error = verify(&bed.store, "a", &b.id_hex(), &Options::default()).unwrap_err();
    assert_eq!(error.kind, Kind::NotFound);
}

#[test]
fn a_damaged_store_fails_verify_and_restore() {
    let bed = bed("damage");
    put(&bed.ws.join("first"), b"first", 0o644);
    put(&bed.ws.join("large"), &noise(2 * CHUNK_SIZE + 5, 9), 0o644);
    let report = snap(&bed, "a");
    let id = report.id_hex();
    let options = Options::default();
    verify(&bed.store, "a", &id, &options).unwrap();
    let chunk = objects(&bed, "a", "chunks").into_iter().find(|p| fs::metadata(p).unwrap().len() == CHUNK_SIZE as u64).unwrap();
    let good = fs::read(&chunk).unwrap();
    let rewrite = |data: &[u8]| {
        fs::set_permissions(&chunk, Permissions::from_mode(0o600)).unwrap();
        fs::write(&chunk, data).unwrap();
    };
    let mut attempt = 0;
    let mut both_fail = |what: &str| {
        let error = verify(&bed.store, "a", &id, &options).unwrap_err();
        assert_eq!(error.kind, Kind::Corrupt, "verify, {what}: {error}");
        attempt += 1;
        let target = bed.dir.join(format!("restored-{attempt}"));
        let error = restore(&bed.store, "a", &id, &target, &options).unwrap_err();
        assert_eq!(error.kind, Kind::Corrupt, "restore, {what}: {error}");
        error.message
    };

    // One flipped bit, same size.
    let mut bad = good.clone();
    bad[100] ^= 0x40;
    rewrite(&bad);
    let message = both_fail("flipped bit");
    assert!(message.contains("does not match its name") && message.contains("INCOMPLETE"), "{message}");
    // The file before the damaged chunk was written; nothing claims success.
    assert_eq!(fs::read(bed.dir.join("restored-1/first")).unwrap(), b"first");

    // Cut short, grown, gone, replaced by a symlink to a good copy.
    rewrite(&good[..1000]);
    both_fail("cut short");
    let mut longer = good.clone();
    longer.push(0);
    rewrite(&longer);
    both_fail("grown");
    fs::remove_file(&chunk).unwrap();
    assert!(both_fail("missing").contains("is missing"));
    fs::write(bed.dir.join("good-copy"), &good).unwrap();
    symlink(bed.dir.join("good-copy"), &chunk).unwrap();
    assert!(both_fail("a symlink").contains("not a regular file"));
    fs::remove_file(&chunk).unwrap();

    // Put back, everything verifies again.
    fs::write(&chunk, &good).unwrap();
    verify(&bed.store, "a", &id, &options).unwrap();

    // A damaged manifest: nothing at all is written.
    let manifest = objects(&bed, "a", "manifests").pop().unwrap();
    let text = fs::read_to_string(&manifest).unwrap();
    fs::set_permissions(&manifest, Permissions::from_mode(0o600)).unwrap();
    fs::write(&manifest, text.replace("first", "fir5t")).unwrap();
    let error = verify(&bed.store, "a", &id, &options).unwrap_err();
    assert_eq!(error.kind, Kind::Corrupt);
    let target = bed.dir.join("restored-manifest");
    let error = restore(&bed.store, "a", &id, &target, &options).unwrap_err();
    assert_eq!(error.kind, Kind::Corrupt);
    assert!(!target.exists(), "an empty target was left behind");
}

#[test]
fn a_chunk_of_the_wrong_size_is_not_trusted_on_its_name() {
    let bed = bed("repair");
    put(&bed.ws.join("file"), &noise(CHUNK_SIZE + 10, 11), 0o644);
    let first = snap(&bed, "a");
    let chunk = objects(&bed, "a", "chunks").into_iter().find(|p| fs::metadata(p).unwrap().len() == 10).unwrap();
    fs::set_permissions(&chunk, Permissions::from_mode(0o600)).unwrap();
    fs::write(&chunk, b"short").unwrap();
    assert!(verify(&bed.store, "a", &first.id_hex(), &Options::default()).is_err());
    // The next snapshot holds the right bytes and finds the size wrong.
    let second = snap(&bed, "a");
    assert_eq!((second.id, second.new_chunks, second.repaired), (first.id, 0, 1));
    verify(&bed.store, "a", &first.id_hex(), &Options::default()).unwrap();
    assert!(objects(&bed, "a", "chunks").iter().all(|p| !p.file_name().unwrap().as_bytes().starts_with(b".tmp")));
}

#[test]
fn hostile_manifests_are_refused_and_nothing_is_written() {
    let bed = bed("hostile");
    // A real chunk to point at: 7 bytes.
    put(&bed.ws.join("payload"), b"payload", 0o644);
    snap(&bed, "a");
    let h = hex(&sha256::digest(b"payload"));
    let outside = bed.dir.join("outside");
    fs::create_dir(&outside).unwrap();
    let out = manifest::escape_bytes(outside.as_os_str().as_bytes());
    let before = scan(&bed.dir.join("ws"));

    let cases: Vec<(&str, String)> = vec![
        ("up and out", format!("f 644 7 0 ../escape {h}\n")),
        ("up and out, deeper", format!("d 755 a\nf 644 7 0 a/../../escape {h}\n")),
        ("up and back in", format!("d 755 a\nf 644 7 0 a/../b {h}\n")),
        ("only dots", format!("f 644 7 0 .. {h}\n")),
        ("a dot", "d 755 .\n".to_string()),
        ("a dot inside", format!("d 755 a\nf 644 7 0 a/./b {h}\n")),
        ("absolute file", format!("f 644 7 0 {out}/absolute {h}\n")),
        ("absolute directory", format!("d 755 {out}/dir\n")),
        ("absolute symlink", format!("l {out}/link target\n")),
        ("file below a symlink", format!("l link {out}\nf 644 7 0 link/evil {h}\n")),
        ("directory below a symlink", format!("l link {out}\nd 755 link/evil\n")),
        ("symlink below a symlink", format!("l link {out}\nl link/evil target\n")),
        ("below a symlink in a directory", format!("d 755 a\nl a/link {out}\nf 644 7 0 a/link/evil {h}\n")),
        ("below a relative symlink", format!("l link ../outside\nf 644 7 0 link/evil {h}\n")),
        ("below a file", format!("f 644 7 0 file {h}\nf 644 7 0 file/child {h}\n")),
        ("parent never declared", format!("f 644 7 0 nowhere/child {h}\n")),
        ("parent declared afterwards", format!("f 644 7 0 a/child {h}\nd 755 a\n")),
        ("symlink, then a file of the same name", format!("l same {out}/via-same\nf 644 7 0 same {h}\n")),
        ("symlink, then a directory of the same name", format!("l same {out}\nd 755 same\nf 644 7 0 same/evil {h}\n")),
        ("the same file twice", format!("f 644 7 0 twice {h}\nf 644 7 0 twice {h}\n")),
        ("empty part", format!("d 755 a\nf 644 7 0 a//b {h}\n")),
        ("slash at the end", "d 755 a/\n".to_string()),
        ("empty path", format!("f 644 7 0  {h}\n")),
        ("NUL in a path", format!("f 644 7 0 a%00b {h}\n")),
        ("NUL in a target", "l link a%00b\n".to_string()),
        ("empty target", "l link \n".to_string()),
        ("setuid file", format!("f 4755 7 0 suid {h}\n")),
        ("setgid directory", "d 2755 sgid\n".to_string()),
        ("sticky directory", "d 1777 sticky\n".to_string()),
        ("mode with a leading zero", format!("f 0644 7 0 file {h}\n")),
        ("mode that is not octal", format!("f 689 7 0 file {h}\n")),
        ("escape that is not canonical", format!("f 644 7 0 %41 {h}\n")),
        ("upper-case escape", format!("f 644 7 0 a%0Ab {h}\n")),
        ("raw byte that must be escaped", format!("f 644 7 0 a;b {h}\n")),
        ("size with a sign", format!("f 644 +7 0 file {h}\n")),
        ("no chunk for 7 bytes", "f 644 7 0 file -\n".to_string()),
        ("a chunk for 0 bytes", format!("f 644 0 0 file {h}\n")),
        ("two chunks for 7 bytes", format!("f 644 7 0 file {h},{h}\n")),
        ("chunk name too short", "f 644 7 0 file abcdef\n".to_string()),
        ("chunk name with a path", format!("f 644 7 0 file ../../{}\n", &h[..58])),
        ("unknown kind of entry", "x 644 thing\n".to_string()),
        ("too few fields", "d 755\n".to_string()),
        ("too many fields", "d 755 a b\n".to_string()),
        ("empty line", format!("\nf 644 7 0 file {h}\n")),
        ("carriage return", "d 755 a\r\n".to_string()),
    ];
    for (what, text) in &cases {
        let id = plant(&bed, "a", text);
        let target = bed.dir.join("target");
        let error = restore(&bed.store, "a", &id, &target, &Options::default()).expect_err(what);
        assert_eq!(error.kind, Kind::Manifest, "{what}: {error}");
        assert!(!target.exists(), "{what}: a target was left behind");
        let error = verify(&bed.store, "a", &id, &Options::default()).expect_err(what);
        assert_eq!(error.kind, Kind::Manifest, "{what}: {error}");
        // Into an empty directory that exists: it stays empty and stays.
        fs::create_dir(&target).unwrap();
        restore(&bed.store, "a", &id, &target, &Options::default()).expect_err(what);
        assert_eq!(fs::read_dir(&target).unwrap().count(), 0, "{what}: something was written");
        fs::remove_dir(&target).unwrap();
        assert_eq!(fs::read_dir(&outside).unwrap().count(), 0, "{what}: something was written outside");
    }
    for raw in ["", "f 644 7 0 file -\n", "pukara-snap-manifest 2\n", "pukara-snap-manifest 1", "pukara-snap-manifest 1\nd 755 a", "\u{feff}pukara-snap-manifest 1\n"] {
        let id = plant_raw(&bed, "a", raw);
        let error = restore(&bed.store, "a", &id, &bed.dir.join("target"), &Options::default()).expect_err(raw);
        assert_eq!(error.kind, Kind::Manifest, "{raw:?}: {error}");
    }

    // Nothing appeared anywhere beside the store.
    let names: BTreeSet<OsString> = fs::read_dir(&bed.dir).unwrap().map(|e| e.unwrap().file_name()).collect();
    let expected: BTreeSet<OsString> = ["outside", "store", "ws"].iter().map(OsString::from).collect();
    assert_eq!(names, expected);
    assert_eq!(scan(&bed.ws), before);
    assert!(!bed.dir.parent().unwrap().join("escape").exists());

    // A manifest that passes every rule but lies about a length is caught
    // when the chunk is read, by restore and by verify.
    let id = plant(&bed, "a", &format!("f 644 5 0 lies {h}\n"));
    let target = bed.dir.join("target");
    let error = restore(&bed.store, "a", &id, &target, &Options::default()).unwrap_err();
    assert_eq!(error.kind, Kind::Manifest);
    assert!(error.message.contains("INCOMPLETE"));
    assert_eq!(verify(&bed.store, "a", &id, &Options::default()).unwrap_err().kind, Kind::Manifest);

    // The second line of defence, on its own: a parent that is a symlink on
    // disk is refused right before a create, whatever the manifest said.
    symlink(&outside, bed.dir.join("planted-link")).unwrap();
    let error = check_parent(&bed.dir.join("planted-link").join("evil")).unwrap_err();
    assert_eq!(error.kind, Kind::Refused);
    check_parent(&outside.join("fine")).unwrap();

    // The helper itself is sound: a harmless manifest written by hand restores.
    let id = plant(&bed, "a", &format!("d 750 dir\nf 640 7 12345 dir/file {h}\nl dir/link file\nf 600 0 0 empty -\n"));
    let target = bed.dir.join("harmless");
    restore(&bed.store, "a", &id, &target, &Options::default()).unwrap();
    let tree = scan(&target);
    assert_eq!(tree[&b"dir"[..]], Node::Dir(0o750));
    assert_eq!(tree[&b"dir/file"[..]], Node::File { mode: 0o640, mtime: 12345, data: b"payload".to_vec() });
    assert_eq!(tree[&b"dir/link"[..]], Node::Link(b"file".to_vec()));
    assert_eq!(tree[&b"empty"[..]], Node::File { mode: 0o600, mtime: 0, data: Vec::new() });
}

#[test]
fn restore_needs_a_target_that_is_new_or_empty() {
    let bed = bed("target");
    put(&bed.ws.join("file"), b"content", 0o644);
    let id = snap(&bed, "a").id_hex();
    let options = Options::default();

    let occupied = bed.dir.join("occupied");
    fs::create_dir(&occupied).unwrap();
    put(&occupied.join("file"), b"mine", 0o644);
    let error = restore(&bed.store, "a", &id, &occupied, &options).unwrap_err();
    assert_eq!(error.kind, Kind::Refused);
    assert_eq!(fs::read(occupied.join("file")).unwrap(), b"mine");
    // Even a hidden file or an empty directory counts.
    fs::remove_file(occupied.join("file")).unwrap();
    fs::create_dir(occupied.join(".hidden")).unwrap();
    assert_eq!(restore(&bed.store, "a", &id, &occupied, &options).unwrap_err().kind, Kind::Refused);

    let a_file = bed.dir.join("a-file");
    put(&a_file, b"mine", 0o644);
    assert_eq!(restore(&bed.store, "a", &id, &a_file, &options).unwrap_err().kind, Kind::Refused);
    assert_eq!(fs::read(&a_file).unwrap(), b"mine");

    // A symlink to an empty directory is not followed.
    let empty = bed.dir.join("empty");
    fs::create_dir(&empty).unwrap();
    let link = bed.dir.join("link-to-empty");
    symlink(&empty, &link).unwrap();
    assert_eq!(restore(&bed.store, "a", &id, &link, &options).unwrap_err().kind, Kind::Refused);
    assert_eq!(fs::read_dir(&empty).unwrap().count(), 0);

    // A target whose parent is missing is not made with all its parents.
    assert_eq!(restore(&bed.store, "a", &id, &bed.dir.join("no/such/parent"), &options).unwrap_err().kind, Kind::Io);
    assert!(!bed.dir.join("no").exists());

    // An empty directory is fine, and so is a new name.
    restore(&bed.store, "a", &id, &empty, &options).unwrap();
    assert_eq!(fs::read(empty.join("file")).unwrap(), b"content");
    restore(&bed.store, "a", &id, &bed.dir.join("new"), &options).unwrap();
    // A second restore into the same place is refused: it is not empty now.
    assert_eq!(restore(&bed.store, "a", &id, &empty, &options).unwrap_err().kind, Kind::Refused);
}

#[test]
fn a_fifo_fails_the_snapshot_and_is_named() {
    let bed = bed("fifo");
    fs::create_dir(bed.ws.join("sub")).unwrap();
    put(&bed.ws.join("a-file"), &noise(1000, 1), 0o644);
    let fifo = bed.ws.join("sub/the-fifo");
    match Command::new("mkfifo").arg(&fifo).status() {
        Ok(status) if status.success() => {}
        other => {
            println!("note: mkfifo is not available here ({other:?}); the fifo test is SKIPPED");
            return;
        }
    }
    let error = take(&bed.store, "a", &bed.ws, "with a fifo", &Options::default()).unwrap_err();
    assert_eq!(error.kind, Kind::Special);
    assert!(error.message.contains("sub/the-fifo") && error.message.contains("a fifo"), "{}", error.message);
    // Refused by the walk, before anything was stored or recorded.
    assert!(objects(&bed, "a", "chunks").is_empty());
    assert!(objects(&bed, "a", "manifests").is_empty());
    assert!(Store::locate(&bed.store, "a").unwrap().snapshots().unwrap().is_empty());
    // Without the fifo the same workspace is fine.
    fs::remove_file(&fifo).unwrap();
    snap(&bed, "a");
}

#[test]
fn setuid_setgid_and_sticky_bits_are_not_restored() {
    let bed = bed("setuid");
    put(&bed.ws.join("tool"), b"#!/bin/sh\n", 0o4755);
    put(&bed.ws.join("group-tool"), b"#!/bin/sh\n", 0o2755);
    fs::create_dir(bed.ws.join("shared")).unwrap();
    fs::set_permissions(bed.ws.join("shared"), Permissions::from_mode(0o3777)).unwrap();
    let source = scan(&bed.ws);
    if !matches!(source[&b"tool"[..]], Node::File { mode: 0o4755, .. }) {
        println!("note: this file system does not keep the setuid bit; the test shows less than it should");
    }
    let report = snap(&bed, "a");
    let target = bed.dir.join("restored");
    restore(&bed.store, "a", &report.id_hex(), &target, &Options::default()).unwrap();
    let restored = scan(&target);
    assert!(matches!(restored[&b"tool"[..]], Node::File { mode: 0o755, .. }));
    assert!(matches!(restored[&b"group-tool"[..]], Node::File { mode: 0o755, .. }));
    assert_eq!(restored[&b"shared"[..]], Node::Dir(0o777));
    // The bits are not even written down.
    let manifest = fs::read_to_string(objects(&bed, "a", "manifests").pop().unwrap()).unwrap();
    assert!(manifest.contains("f 755 ") && manifest.contains("d 777 shared"), "{manifest}");
}

#[test]
fn caps_are_enforced() {
    let bed = bed("caps");
    fs::create_dir_all(bed.ws.join("d1/d2")).unwrap();
    put(&bed.ws.join("d1/d2/hundred"), &noise(100, 1), 0o644);
    put(&bed.ws.join("ninety"), &noise(90, 2), 0o644);
    symlink("0123456789", bed.ws.join("link")).unwrap();
    // 5 entries, 190 bytes, longest path 13 bytes, 2 directories deep.
    let fits = Options {
        max_entries: 5,
        max_path_len: 13,
        max_depth: 2,
        max_file_size: 100,
        max_total_bytes: 190,
        max_link_target: 10,
        max_manifest_bytes: 400,
        ..Options::default()
    };
    let report = take(&bed.store, "fits", &bed.ws, "at the caps", &fits).unwrap();
    let id = report.id_hex();
    restore(&bed.store, "fits", &id, &bed.dir.join("fits"), &fits).unwrap();

    let cases: Vec<(&str, Options, &str)> = vec![
        ("entries", Options { max_entries: 4, ..fits.clone() }, "more than 4 entries"),
        ("path", Options { max_path_len: 12, ..fits.clone() }, "d1/d2/hundred"),
        ("depth", Options { max_depth: 1, ..fits.clone() }, "d1/d2"),
        ("file", Options { max_file_size: 99, ..fits.clone() }, "d1/d2/hundred"),
        ("total", Options { max_total_bytes: 189, ..fits.clone() }, "more than 189 bytes"),
        ("target", Options { max_link_target: 9, ..fits.clone() }, "link"),
        ("manifest", Options { max_manifest_bytes: 200, ..fits.clone() }, "manifest"),
    ];
    for (n, (what, options, needle)) in cases.iter().enumerate() {
        let cell = format!("cell-{n}");
        let error = take(&bed.store, &cell, &bed.ws, "over a cap", options).expect_err(what);
        assert_eq!(error.kind, Kind::Cap, "{what}: {error}");
        assert!(error.message.contains(needle), "{what}: {error}");
        assert!(Store::locate(&bed.store, &cell).unwrap().snapshots().unwrap().is_empty(), "{what}");
        if *what != "manifest" {
            assert!(objects(&bed, &cell, "chunks").is_empty(), "{what}: chunks were written before the refusal");
        }
        // The same caps hold when a snapshot is read back.
        let error = restore(&bed.store, "fits", &id, &bed.dir.join("over"), options).expect_err(what);
        assert_eq!(error.kind, if *what == "manifest" { Kind::Corrupt } else { Kind::Manifest }, "{what}: {error}");
        assert!(!bed.dir.join("over").exists());
        assert!(verify(&bed.store, "fits", &id, options).is_err(), "{what}");
    }
}

fn grow(path: &Path) {
    OpenOptions::new().append(true).open(path).unwrap().write_all(b"+").unwrap();
}

fn grow_once(path: &Path) {
    static DONE: AtomicBool = AtomicBool::new(false);
    if !DONE.swap(true, Ordering::SeqCst) {
        grow(path);
    }
}

fn touch_always(path: &Path) {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let seconds = 1_000_000 + NEXT.fetch_add(1, Ordering::SeqCst) as u64;
    File::options().write(true).open(path).unwrap().set_modified(UNIX_EPOCH + Duration::from_secs(seconds)).unwrap();
}

#[test]
fn a_file_that_keeps_changing_fails_the_snapshot() {
    let bed = bed("changing");
    put(&bed.ws.join("busy"), b"0123456789", 0o644);
    let options = Options { on_open: Some(grow), ..Options::default() };
    let error = take(&bed.store, "a", &bed.ws, "busy", &options).unwrap_err();
    assert_eq!(error.kind, Kind::Changed);
    assert!(error.message.contains("ws/busy") && error.message.contains("4 tries"), "{}", error.message);
    assert_eq!(fs::read(bed.ws.join("busy")).unwrap(), b"0123456789++++");
    assert!(Store::locate(&bed.store, "a").unwrap().snapshots().unwrap().is_empty());

    // Same size, another time stamp: also a change.
    let options = Options { on_open: Some(touch_always), read_retries: 1, ..Options::default() };
    let error = take(&bed.store, "a", &bed.ws, "touched", &options).unwrap_err();
    assert_eq!(error.kind, Kind::Changed);
    assert!(error.message.contains("2 tries"), "{}", error.message);
    // A file that vanishes after the walk fails the snapshot as well.
    fn vanish(path: &Path) {
        let _ = fs::remove_file(path.with_file_name("later"));
    }
    put(&bed.ws.join("later"), b"soon gone", 0o644);
    let options = Options { on_open: Some(vanish), ..Options::default() };
    let error = take(&bed.store, "a", &bed.ws, "vanishing", &options).unwrap_err();
    assert_eq!(error.kind, Kind::Changed);
    assert!(error.message.contains("ws/later") && error.message.contains("vanished"), "{}", error.message);
}

#[test]
fn a_file_that_changed_once_is_read_again() {
    let bed = bed("changed-once");
    put(&bed.ws.join("settling"), b"0123456789", 0o644);
    let options = Options { on_open: Some(grow_once), ..Options::default() };
    let report = take(&bed.store, "a", &bed.ws, "settled", &options).unwrap();
    assert_eq!(report.bytes, 11);
    let target = bed.dir.join("restored");
    restore(&bed.store, "a", &report.id_hex(), &target, &Options::default()).unwrap();
    // What was stored is one state of the file, the later one, not a mix.
    assert_eq!(fs::read(target.join("settling")).unwrap(), b"0123456789+");
}

#[test]
fn only_a_snapshot_that_the_index_names_is_one() {
    let bed = bed("named");
    // The cell writes the text of a manifest into a file. It is stored as a
    // chunk, under the hash a manifest of that text would have.
    let forged = format!("{MAGIC}\nl gotcha /etc\n");
    put(&bed.ws.join("looks-like-a-manifest"), forged.as_bytes(), 0o644);
    let real = snap(&bed, "a");
    let forged_id = hex(&sha256::digest(forged.as_bytes()));
    assert!(objects(&bed, "a", "chunks").iter().any(|p| p.file_name().unwrap() == forged_id.as_str()));
    let options = Options::default();
    for id in [forged_id.as_str(), &"0".repeat(64)] {
        let target = bed.dir.join("target");
        let error = restore(&bed.store, "a", id, &target, &options).unwrap_err();
        assert_eq!(error.kind, Kind::NotFound, "{error}");
        assert!(!target.exists());
        assert_eq!(verify(&bed.store, "a", id, &options).unwrap_err().kind, Kind::NotFound);
    }
    // Even named by the index, a chunk is not read as a manifest: the two
    // are kept in different directories.
    let store = Store::locate(&bed.store, "a").unwrap();
    {
        let (mut index, _) = Journal::open(&store.index_path()).unwrap();
        let named = TakeReport { id: sha256::digest(forged.as_bytes()), ..TakeReport::default() };
        record_snapshot(&mut index, "named by hand", &named).unwrap();
    }
    let error = restore(&bed.store, "a", &forged_id, &bed.dir.join("target"), &options).unwrap_err();
    assert_eq!(error.kind, Kind::Corrupt);
    assert!(error.message.contains("manifest") && error.message.contains("missing"), "{error}");

    // Ids that are not ids, and cells that are not there.
    for id in ["", "abc", &real.id_hex().to_uppercase(), &format!("{}/", &real.id_hex()[..63]), "../../../../etc/passwd"] {
        assert_eq!(restore(&bed.store, "a", id, &bed.dir.join("target"), &options).unwrap_err().kind, Kind::Usage, "{id:?}");
        assert_eq!(verify(&bed.store, "a", id, &options).unwrap_err().kind, Kind::Usage, "{id:?}");
    }
    assert_eq!(restore(&bed.store, "nobody", &real.id_hex(), &bed.dir.join("target"), &options).unwrap_err().kind, Kind::NotFound);
    assert_eq!(verify(&bed.store, "nobody", &real.id_hex(), &options).unwrap_err().kind, Kind::NotFound);
    assert!(!bed.dir.join("target").exists());
    assert!(!bed.store.join("nobody").exists());
}

#[test]
fn a_changed_index_is_detected() {
    let bed = bed("index");
    put(&bed.ws.join("file"), b"one", 0o644);
    let first = snap(&bed, "a");
    put(&bed.ws.join("file"), b"two", 0o644);
    let second = snap(&bed, "a");
    let store = Store::locate(&bed.store, "a").unwrap();
    let (listed, head) = store.index().unwrap();
    assert_eq!(listed.iter().map(|s| s.id).collect::<Vec<_>>(), [first.id, second.id]);
    assert_eq!(head, journal::verify(&store.index_path()).unwrap()[1].hash);

    let index = store.index_path();
    let good = fs::read_to_string(&index).unwrap();
    let options = Options::default();
    let refused = |text: String, what: &str| {
        fs::write(&index, text).unwrap();
        assert_eq!(store.snapshots().unwrap_err().kind, Kind::Corrupt, "{what}");
        assert_eq!(verify(&bed.store, "a", &first.id_hex(), &options).unwrap_err().kind, Kind::Corrupt, "{what}");
        let target = bed.dir.join("target");
        assert_eq!(restore(&bed.store, "a", &first.id_hex(), &target, &options).unwrap_err().kind, Kind::Corrupt, "{what}");
        assert!(!target.exists());
        // No new snapshot is added to an index that does not verify.
        assert_eq!(take(&bed.store, "a", &bed.ws, "after", &options).unwrap_err().kind, Kind::Corrupt, "{what}");
        assert_eq!(fs::read_to_string(&index).unwrap().lines().count(), 2, "{what}");
    };
    // The label of the first snapshot changed; the two records swapped.
    refused(good.replacen("label=test", "label=best", 1), "changed label");
    let lines: Vec<&str> = good.lines().collect();
    refused(format!("{}\n{}\n", lines[1], lines[0]), "swapped records");
    // The first record dropped, so that only the second snapshot is left.
    fs::write(&index, format!("{}\n", lines[1])).unwrap();
    assert_eq!(store.snapshots().unwrap_err().kind, Kind::Corrupt);

    fs::write(&index, &good).unwrap();
    assert_eq!(store.snapshots().unwrap().len(), 2);
    // Stated limit of the journal (no anchor in the alpha): cutting the last
    // record off verifies, and the second snapshot is then unknown.
    fs::write(&index, format!("{}\n", lines[0])).unwrap();
    assert_eq!(store.snapshots().unwrap().len(), 1);
    assert_eq!(verify(&bed.store, "a", &second.id_hex(), &options).unwrap_err().kind, Kind::NotFound);
}

#[test]
fn symlinks_are_recorded_and_never_followed() {
    let bed = bed("symlinks");
    let secret = bed.dir.join("secret");
    fs::create_dir(&secret).unwrap();
    put(&secret.join("key"), b"-----BEGIN SECRET-----", 0o600);
    symlink(&secret, bed.ws.join("to-dir")).unwrap();
    symlink(secret.join("key"), bed.ws.join("to-file")).unwrap();
    symlink(".", bed.ws.join("loop")).unwrap();
    put(&bed.ws.join("plain"), b"plain", 0o644);

    let report = snap(&bed, "a");
    assert_eq!((report.files, report.dirs, report.links, report.bytes), (1, 0, 3, 5));
    // The secret is nowhere in the store.
    for object in objects(&bed, "a", "chunks") {
        assert_ne!(fs::read(object).unwrap(), b"-----BEGIN SECRET-----");
    }
    let target = bed.dir.join("restored");
    restore(&bed.store, "a", &report.id_hex(), &target, &Options::default()).unwrap();
    let restored = scan(&target);
    assert_eq!(restored[&b"to-dir"[..]], Node::Link(secret.as_os_str().as_bytes().to_vec()));
    assert_eq!(restored[&b"loop"[..]], Node::Link(b".".to_vec()));
    assert_eq!(restored.len(), 4);
    // Restoring made links; it wrote nothing through them.
    assert_eq!(fs::read_dir(&secret).unwrap().count(), 1);
    assert_eq!(fs::read(secret.join("key")).unwrap(), b"-----BEGIN SECRET-----");

    // A workspace that is itself a symlink is not followed either.
    let link = bed.dir.join("ws-link");
    symlink(&bed.ws, &link).unwrap();
    let error = take(&bed.store, "a", &link, "through a link", &Options::default()).unwrap_err();
    assert_eq!(error.kind, Kind::Refused);
}

#[test]
fn hard_links_become_separate_files() {
    let bed = bed("hardlinks");
    put(&bed.ws.join("name-one"), &noise(1000, 3), 0o644);
    fs::hard_link(bed.ws.join("name-one"), bed.ws.join("name-two")).unwrap();
    let report = snap(&bed, "a");
    assert_eq!((report.files, report.chunks, report.new_chunks), (2, 2, 1));
    let target = bed.dir.join("restored");
    restore(&bed.store, "a", &report.id_hex(), &target, &Options::default()).unwrap();
    let (one, two) = (fs::metadata(target.join("name-one")).unwrap(), fs::metadata(target.join("name-two")).unwrap());
    assert_ne!(one.ino(), two.ino());
    assert_eq!((one.nlink(), two.nlink()), (1, 1));
    assert_eq!(fs::read(target.join("name-one")).unwrap(), fs::read(target.join("name-two")).unwrap());
}

#[test]
fn arguments_are_checked() {
    let bed = bed("arguments");
    put(&bed.ws.join("file"), b"content", 0o644);
    let options = Options::default();
    let long_cell = "c".repeat(33);
    for cell in ["", ".", "..", "a/b", "../a", "A", "-a", "a b", "a.b", long_cell.as_str()] {
        assert_eq!(take(&bed.store, cell, &bed.ws, "label", &options).unwrap_err().kind, Kind::Usage, "{cell:?}");
        assert_eq!(restore(&bed.store, cell, &"0".repeat(64), &bed.dir.join("t"), &options).unwrap_err().kind, Kind::Usage, "{cell:?}");
    }
    assert!(!bed.store.exists(), "a refused command made the store");
    let long_label = "l".repeat(129);
    for label in ["", long_label.as_str()] {
        assert_eq!(take(&bed.store, "a", &bed.ws, label, &options).unwrap_err().kind, Kind::Usage);
    }
    // A label may hold anything else; the index escapes it.
    take(&bed.store, "a", &bed.ws, "tab\there; key=value\nnew line ñ", &options).unwrap();
    assert_eq!(Store::locate(&bed.store, "a").unwrap().snapshots().unwrap()[0].label, "tab\there; key=value\nnew line ñ");

    // The store and the workspace must be apart.
    assert_eq!(take(&bed.ws.join("store"), "a", &bed.ws, "inside", &options).unwrap_err().kind, Kind::Refused);
    assert!(!bed.ws.join("store").exists(), "a refused snapshot made a store inside the workspace");
    symlink(&bed.store, bed.dir.join("store-link")).unwrap();
    assert_eq!(take(&bed.dir.join("store-link"), "a", &bed.store, "by another name", &options).unwrap_err().kind, Kind::Refused);
    assert_eq!(take(&bed.store, "a", &bed.dir, "around", &options).unwrap_err().kind, Kind::Refused);
    assert_eq!(take(&bed.store, "a", &bed.store.join("a"), "itself", &options).unwrap_err().kind, Kind::Refused);
    assert_eq!(take(&bed.store, "a", &bed.ws.join("file"), "a file", &options).unwrap_err().kind, Kind::Refused);
    assert_eq!(take(&bed.store, "a", &bed.dir.join("missing"), "missing", &options).unwrap_err().kind, Kind::Io);

    // While one snapshot of a cell runs, a second one is refused.
    let (lock, _) = Journal::open(&Store::locate(&bed.store, "a").unwrap().index_path()).unwrap();
    let error = take(&bed.store, "a", &bed.ws, "at the same time", &options).unwrap_err();
    assert_eq!(error.kind, Kind::Refused);
    assert!(error.message.contains("in use"), "{error}");
    drop(lock);
    take(&bed.store, "a", &bed.ws, "afterwards", &options).unwrap();
}

#[test]
fn the_manifest_is_the_text_the_readme_describes() {
    let bed = bed("format");
    fs::create_dir(bed.ws.join("src")).unwrap();
    fs::set_permissions(bed.ws.join("src"), Permissions::from_mode(0o750)).unwrap();
    put(&bed.ws.join("src/main file.rs"), b"fn main() {}\n", 0o640);
    put(&bed.ws.join("empty"), b"", 0o600);
    put(&bed.ws.join("big"), &noise(CHUNK_SIZE + 1, 6), 0o644);
    symlink("src/main file.rs", bed.ws.join("link")).unwrap();
    for name in ["src/main file.rs", "empty", "big"] {
        File::options().write(true).open(bed.ws.join(name)).unwrap().set_modified(UNIX_EPOCH + Duration::from_secs(1_700_000_000)).unwrap();
    }
    let report = snap(&bed, "a");
    let big = noise(CHUNK_SIZE + 1, 6);
    let expected = format!(
        "pukara-snap-manifest 1\n\
         f 644 65537 1700000000 big {},{}\n\
         f 600 0 1700000000 empty -\n\
         l link src/main%20file.rs\n\
         d 750 src\n\
         f 640 13 1700000000 src/main%20file.rs {}\n",
        hex(&sha256::digest(&big[..CHUNK_SIZE])),
        hex(&sha256::digest(&big[CHUNK_SIZE..])),
        hex(&sha256::digest(b"fn main() {}\n")),
    );
    let stored = fs::read_to_string(Store::locate(&bed.store, "a").unwrap().object_path(Object::Manifest, &report.id)).unwrap();
    assert_eq!(stored, expected);
    assert_eq!(report.id, sha256::digest(expected.as_bytes()));
    // One record in the index, with the fields the README lists.
    let records = journal::verify(&bed.store.join("a/index")).unwrap();
    assert_eq!(records.len(), 1);
    let record = &records[0];
    assert_eq!(record.kind, "snapshot");
    let id = report.id_hex();
    for (key, value) in [("id", id.as_str()), ("manifest", id.as_str()), ("label", "test"), ("files", "3"), ("dirs", "1"), ("links", "1"), ("bytes", "65550"), ("chunks", "3"), ("new_chunks", "3")] {
        assert_eq!(record.get(key), Some(value), "{key}");
    }
}

#[test]
fn manifest_text_round_trips() {
    let entries = vec![
        Entry::Dir { path: b"d".to_vec(), mode: 0o755 },
        Entry::File { path: b"d/file with space".to_vec(), mode: 0o644, size: 3, mtime: -5, chunks: vec![[7u8; 32]] },
        Entry::File { path: b"d/\xff\xfe raw".to_vec(), mode: 0, size: 0, mtime: 0, chunks: Vec::new() },
        Entry::File { path: b"two".to_vec(), mode: 0o777, size: CHUNK_SIZE as u64 + 1, mtime: i64::MAX, chunks: vec![[1u8; 32], [2u8; 32]] },
        Entry::Link { path: b"d/l".to_vec(), target: b"../x\ny".to_vec() },
    ];
    let text = manifest::encode(&entries);
    assert_eq!(manifest::parse(text.as_bytes(), &Options::default()).unwrap(), entries);
    assert!(text.is_ascii());

    // The local escape for bytes is `journal::escape` wherever that applies,
    // and both directions agree with it.
    for text in ["plain/path.rs", "with space", "ñandú 日本", "a%b;c=d\te\nf", "", "._:/@+,-", "\u{0}\u{7f}"] {
        let escaped = manifest::escape_bytes(text.as_bytes());
        assert_eq!(escaped, journal::escape(text));
        assert_eq!(manifest::unescape_bytes(&escaped).unwrap(), text.as_bytes());
        assert_eq!(journal::unescape(&escaped).as_deref(), Some(text));
    }
    let raw = b"\xff/\x80 x".to_vec();
    assert_eq!(manifest::escape_bytes(&raw), "%ff/%80%20x");
    assert_eq!(manifest::unescape_bytes("%ff/%80%20x").unwrap(), raw);
    for bad in ["%", "%4", "%zz", "%41", "%2F", "%2f", "a b", "a\nb", "ñ"] {
        assert_eq!(manifest::unescape_bytes(bad), None, "{bad:?}");
    }
    assert_eq!((manifest::chunk_count(0), manifest::chunk_count(1)), (0, 1));
    assert_eq!((manifest::chunk_count(CHUNK_SIZE as u64), manifest::chunk_count(CHUNK_SIZE as u64 + 1)), (1, 2));
}

#[test]
fn the_command_line_runs_end_to_end() {
    let bed = bed("cli");
    put(&bed.ws.join("-file"), b"content", 0o644);
    let run = |args: &[&OsStr]| cli::run(&args.iter().map(|a| a.to_os_string()).collect::<Vec<_>>());
    let store = bed.store.as_os_str();
    let s = OsStr::new;
    assert_eq!(run(&[s("--store"), store, s("take"), s("a"), bed.ws.as_os_str(), s("--label")]), 0);
    assert_eq!(run(&[s("--store"), store, s("list"), s("a")]), 0);
    assert_eq!(run(&[s("--store"), store, s("check"), s("a")]), 0);
    let id = hex(&Store::locate(&bed.store, "a").unwrap().snapshots().unwrap()[0].id);
    assert_eq!(run(&[s("--store"), store, s("verify"), s("a"), s(&id)]), 0);
    let target = bed.dir.join("-target");
    assert_eq!(run(&[s("--store"), store, s("restore"), s("a"), s(&id), target.as_os_str()]), 0);
    assert_eq!(fs::read(target.join("-file")).unwrap(), b"content");
    // Failures are 1, wrong usage is 2.
    assert_eq!(run(&[s("--store"), store, s("restore"), s("a"), s(&id), target.as_os_str()]), 1);
    assert_eq!(run(&[s("--store"), store, s("verify"), s("a"), s(&"0".repeat(64))]), 1);
    assert_eq!(run(&[s("--store"), store, s("list"), s("nobody")]), 1);
    assert_eq!(run(&[s("--store"), store, s("check"), s("nobody")]), 1);
    assert_eq!(run(&[s("--store"), store, s("verify"), s("a"), s("not-an-id")]), 2);
    assert_eq!(run(&[s("--store"), store, s("take"), s("a"), bed.ws.as_os_str()]), 2);
    assert_eq!(run(&[s("--store"), store, s("take"), s("../a"), bed.ws.as_os_str(), s("label")]), 2);
    assert_eq!(run(&[s("--store"), store, s("prune"), s("a")]), 2);
    assert_eq!(run(&[s("take"), s("a"), bed.ws.as_os_str(), s("label")]), 2);
    assert_eq!(run(&[s("--store"), store]), 2);
    assert_eq!(run(&[]), 2);
    assert_eq!(run(&[s("--help")]), 0);
    fs::write(bed.store.join("a/index"), "not a journal\n").unwrap();
    assert_eq!(run(&[s("--store"), store, s("check"), s("a")]), 1);
    assert_eq!(run(&[s("--store"), store, s("list"), s("a")]), 1);
}
