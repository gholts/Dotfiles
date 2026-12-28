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
| `Control-Return` | Show the entry |

The entry view lists the username, password, URL, TOTP, TOTP plus password, notes, custom fields and attachments.

| Key | Action |
| --- | --- |
| `Return`, `Command-C` | Copy the field, or save the attachment to Downloads |
| `Space` | Show or hide a protected value, or open the full notes |
| `Escape` | Back to the results |

## Configuration

| Setting | Meaning |
| --- | --- |
| Keyword | Keyword that searches the database, `kp` by default. |
| Database | The `.kdbx` file. |
| Key File | The key file that unlocks the database. |
| Clear Clipboard After | Seconds before a copied secret is cleared, 30 by default, at most 3600. 0 keeps it. |

The database must be protected by a key file alone. Databases that KeePass 2 saved with a key file and an empty password open too.

## Behaviour

Search uses an index in the workflow cache folder, so typing doesn't unlock the database. The index is rebuilt when the database or key file changes and is deleted when unlocking fails or the configured database or key file is missing or changed. Every word typed must start a word of the title, username, group, URL host or tags. Entries in the recycle bin aren't listed. Protected titles, usernames and URLs, and those containing a field reference, aren't indexed and show as dots. Passwords, notes, custom field values, TOTP seeds and attachments are read from the database only when an entry is opened, copied or shown. Protected values and values containing a field reference stay hidden until shown.

Copies stay on this Mac and are marked concealed and transient so clipboard managers skip them. Passwords, TOTP codes, protected values and values containing a field reference are cleared from the clipboard after the configured delay unless something else was copied since. Other copied values aren't cleared.

Field references (`{REF:…}`) are resolved only when a value is copied or shown, as KeePassXC resolves them. A value can't be copied or shown if one of its references is malformed, isn't written as `{REF:`, sits inside other braces or another reference, leads more than five references deep or brings the total over 256, or if it or a value it references contains a reference and is wrapped in `\{…\}`. Other placeholders, such as `{TITLE}`, `{USERNAME}` or `{S:…}`, and other escaped braces are copied and shown as typed, including inside a referenced value.

Attachments are saved to Downloads under a new name if the file exists, quarantined like downloads and shown in Finder.

## Supported

- AES-256 and ChaCha20 ciphers.
- Argon2d, Argon2id and AES-KDF.
- Gzip compression.
- TOTP in KeePassXC, KeeOTP and legacy formats, including Steam, and KeePass 2 `TimeOtp` fields with UTF-8, hex, Base32 or Base64 seeds.

Key files can be KeePass XML key files (version 1.0 or 2.0, UTF-8, up to 1 MB, laid out as KeePass writes them), 32-byte or 64-character hex keys, or any other file up to 1 GB, which is hashed. Other XML key files are refused rather than hashed.

## Not supported

- Master passwords, alone or together with a key file.
- Twofish-encrypted databases.
- KDBX 1 and 2: KeePass 1 `.kdb` files and KDBX files older than version 3.
- HMAC-based one-time passwords (HOTP, KeePass 2 `HmacOtp` fields). These fields are treated as protected custom fields.
- Databases over 128 MB, as a file or once decrypted.

## Limits

- AES-KDF: up to 200,000,000 rounds.
- Argon2: up to 1 GB of memory, 64 lanes and 65,536 iterations, with memory times iterations up to about 16 GB, for example 64 MB with 255 iterations.
- Up to 100,000 entries, 100,000 groups, 100,000 attachments and 4,096 fields per entry.
- The index is at most 64 MB.

## Security

- The workflow never writes to the database or the key file. It writes only its index, attachments you save, and the clipboard.
- The index holds the unprotected titles, usernames, URLs, group names and tags, and the names of custom fields and attachments. It is readable only by you.
- Values that are shown, including the full notes, are sent to Alfred to display.
