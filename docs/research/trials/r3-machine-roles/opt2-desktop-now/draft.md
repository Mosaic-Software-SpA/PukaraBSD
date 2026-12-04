# R3, option 2: the text it would put in the decision list (draft)

A draft for the maintainer, never applied to `docs/plans/`. Row letters:
BY is the next free one at `d48e75f`; each trial's draft stands alone.
Section 6.7 of the third audit lists what a desktop in tier 1 revises; each
revision below is written out.

> | G | **Graphics and a desktop are in tier 1** on the supported machines; their graphics drivers are in the default kernel. | Reverses plan 16's exclusion of DRM from tier 1 for the drivers of the supported machines. |

> | AS | **Tier 1 has a desktop and uses remote models by default; the model provider is a named party in the threat model.** | `THREAT_MODEL.md`. |

> | BS (revised) | **Packages add entries through their own signed lists, taken in only at early boot. Entries of the host class (the desktop, its applications and their libraries, listed in the release manifest) are valid on the host; all other package entries are valid only inside a cell. No interpreter is in the host class.** | The host runs package code it did not build. Adding a host-class package is a release change. A browser in the host class generates code at run time, which load-time verification does not check (it checks files): the host then runs only signed files and the code signed programs generate. |

> | AH (revised) | **A curated set, built and signed by us, except the desktop class, whose OpenBSD binary packages are re-listed under our release key after `signify` verification against OpenBSD's package key.** | We vouch for bytes we did not build. |

> | Q (revised) | **The reserved console screen is the desktop's approval screen,** owned by the broker alone; the separate approval session stays available. | Needs VT switching under the chosen desktop (unverified for Wayland, third audit 6.3). |

> | D8 (revised) | **Default-deny egress for cells and agent labels; people's sessions get outbound traffic, with inbound closed.** | No exfiltration control for people's own processes. |

> | AF (revised) | **Laptops may hibernate to the encrypted swap; suspend to memory stays off; resume always asks for the passphrase.** | See R8. |

> | BY | **The desktop of tier 1 is chosen by a test on the business's laptops: labwc on Wayland first, Xfce on X11 if it fails.** | Under X11 any client can read every other client's input and screen (third audit 6.3); the agent has no window of its own. |

Also needed, as rows or plan text: a licence class for packages in the
release but not in base (C and the licensing list); the `wxallowed`
workspace for Codex named in R (6.4); D7's signed Wi-Fi firmware set
(finding 12); H's approved removable disk (R8); the person's own cell
(R5); and `THREAT_MODEL.md` line 23 rewritten:

> Tier 1 has a desktop (decision G as revised). Window-system clients,
> the browser and the office suite are in scope; agents have no window of
> their own and run in cells beside the person's session.
