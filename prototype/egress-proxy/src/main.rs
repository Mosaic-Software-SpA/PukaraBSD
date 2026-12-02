// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    std::process::exit(pukara_egress::cli::run(&args));
}
