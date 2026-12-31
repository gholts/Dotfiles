# KeePass Alfred Workflow

Search a KeePass database that is unlocked by a key file, and copy from it. KDBX 4 and 3.1 are read natively, so KeePassXC isn't needed. The database and key file are opened read-only and are never changed.

## Usage

`kp <query>` searches titles, usernames, groups, URL hosts and tags.

| Key | Action |
| --- | --- |
| `Return` | Copy password |
| `Command-Return` | Copy username |
| `Option-Return` | Copy URL |
| `Command-Option-Return` | Copy notes |
| `Control-Return` | Copy TOTP code |
| `Shift-Return` | Show the entry |

The entry view lists the username, password, URL, notes, custom fields, attachments, TOTP and TOTP plus password.

| Key | Action |
| --- | --- |
| `Return`, `Command-C` | Copy the field, or save the attachment to Downloads |
| `Space` | Show or hide a protected value, or open the notes sheet (up to 65,536 characters) |
| `Escape` | Back to the results |

## Configuration

| Setting | Meaning |
| --- | --- |
| Keyword | Keyword that searches the database, `kp` by default. |
| Database | The `.kdbx` file. |
| Key File | The key file that unlocks the database. |
| Clear Clipboard After | Seconds before a copied secret, note or custom field is cleared, 30 by default, at most 3600. 0 keeps it. |

The database must be protected by a key file alone. Databases that KeePass 2 saved with a key file and an empty password open too.

## Behaviour

Search uses an encrypted, authenticated index at `search-v7/index` in Alfred's workflow cache folder, keyed from the key file and the database's outer header, so typing doesn't unlock the database. The index holds entry UUIDs, unprotected titles, usernames and URL hosts, has-password, has-notes, has-URL and has-TOTP flags, which of title, username and URL are hidden, group names, tags, custom field names with their SHA-256 hashes, and sanitized attachment names with SHA-256 hashes of the original attachment names—never full URLs, passwords, notes, field values, TOTP data or attachments. It is rebuilt when the database or key file changes. Search runs uncached when `alfred_workflow_cache` isn't set, the cache folder is unsafe, or the database or key file lives inside the cache folder. A forced kill during a write can leave an encrypted `.tmp.*` file in `search-v7`, which the next search removes.

Every word typed must start a word of the title, username, group, URL host or tags. Results carry no `uid`, so Alfred has nothing to learn from. Entries in the recycle bin aren't listed. Protected titles, usernames and URLs, and those containing a field reference, aren't indexed and show as dots. Notes stay masked in the entry view until opened with Space; unprotected custom fields, the full URL and TOTP rows load only for the selected entry. Long single-line previews (up to 16,384 characters) and the notes sheet (up to 65,536 characters) are shortened; copying uses the full value. Protected string values of current entries must be valid UTF-8; databases containing invalid UTF-8 in those values are rejected as damaged.

Copies stay on this Mac and are marked concealed and transient so clipboard managers skip them. Passwords, TOTP codes, notes, all custom fields, protected values and values containing a field reference are cleared from the clipboard after the configured delay unless something else was copied since or the delay is 0. If the clear helper can't be started, the clipboard is cleared immediately if still unchanged and copying reports an error. Unprotected usernames and URLs aren't cleared.

Field references (`{REF:…}`) are resolved only when a value is copied or shown, as KeePassXC resolves them. A value can't be copied or shown if one of its references is malformed, isn't written as `{REF:`, sits inside other braces or another reference, leads more than five references deep or brings the total over 256, or if it or a value it references contains a reference and is wrapped in `\{…\}`. Other placeholders, such as `{TITLE}`, `{USERNAME}` or `{S:…}`, and other escaped braces are copied and shown as typed, including inside a referenced value.

Attachments are saved to Downloads under the same sanitized name shown in the entry view (numbered if the file exists), quarantined like downloads and shown in Finder.

## Supported

- AES-256 and ChaCha20 ciphers.
- Argon2d, Argon2id and AES-KDF.
- Gzip compression.
- TOTP in KeePassXC, KeeOTP and legacy formats, including Steam, and KeePass 2 `TimeOtp` fields with UTF-8, hex, Base32 or Base64 seeds.

Key files can be KeePass XML key files (version 1.0 or 2.0, UTF-8, up to 1 MB, laid out as KeePass writes them), 32-byte or 64-character hex keys, or any other file up to 1 GB, which is hashed. Other XML key files are refused rather than hashed. Large hashed key files are read on every search (for example, a 100 MB key file adds roughly 50 ms per keystroke); use a small generated random key file.

## Not supported

- Master passwords, alone or together with a key file.
- Twofish-encrypted databases.
- KDBX 3.1 databases encrypted with ChaCha20, because that format cannot detect changes made without the key.
- KDBX 3.1 databases whose XML carries no header hash, for the same reason.
- KDBX 1 and 2: KeePass 1 `.kdb` files and KDBX files older than version 3.
- HMAC-based one-time passwords (HOTP, KeePass 2 `HmacOtp` fields). These fields are treated as protected custom fields.
- Databases over 128 MB, as a file or once decrypted.

## Limits

- AES-KDF: up to 200,000,000 rounds.
- Argon2: up to 1 GB of memory, 64 lanes and 65,536 iterations, with memory times iterations up to about 16 GB, for example 64 MB with 255 iterations.
- Up to 100,000 entries, 100,000 groups, 100,000 attachments and 4,096 fields per entry.
- The index is at most 64 MB. Past that it leaves out custom field and attachment names, which then appear once the entry has loaded.

## Security

- The workflow opens the database and key file read-only and never modifies them. It skips cache changes when it cannot safely identify both inputs.
- Decrypting the index requires the key file and the database header, and skips the database's slow key derivation. A guessable key file puts the index at risk; use a strong random key file.
- A cache hit checks the database header and file metadata; only unlocking verifies the full database.
- Index file size and timing remain visible, and old cache files, snapshots or backups may survive on disk. Large key files and cloud-evicted databases can slow search.
- A process with your permissions can replace files or the workflow itself.
- Memory cleanup wipes owned buffers and keeps unused protected values encrypted, but cannot erase every framework, swap, crash or output copy.
- Alfred may retain typed searches and displayed values, and process arguments expose search words and action metadata (never secret values) while commands run.
- Long previews can be shortened; copying uses the full value.
- Clipboard clearing is best effort; other apps may retain copies. Saved attachments remain on disk.
