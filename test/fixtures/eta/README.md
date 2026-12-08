# ETA golden fixtures (public Egyptian Tax Authority samples)

Downloaded on 2026-12-08 from the official ETA eInvoicing SDK. Content unmodified; the two `.json` files
were only normalized from CRLF to LF (JSON whitespace is not significant for the serialization).
`one-doc-serialized.json.txt` has no line breaks and is stored exactly as published.
They are the reference for `EtaCanonicalSerializer` (document serialization approach).

| File | Official URL |
|---|---|
| `one-doc.json` (unsigned sample document) | https://sdk.invoicing.eta.gov.eg/files/one-doc.json |
| `one-doc-serialized.json.txt` (expected canonical text, before SHA256) | https://sdk.invoicing.eta.gov.eg/files/one-doc-serialized.json.txt |
| `one-doc-I.json` (same document + issuer signature) | https://sdk.invoicing.eta.gov.eg/files/one-doc-I.json |

Pages that reference them:
- https://sdk.invoicing.eta.gov.eg/document-serialization-approach/
- https://sdk.invoicing.eta.gov.eg/signature-creation/

Notes:
- The samples are older than the current structure (they use `documentTypeVersion` 0.9 and `itemType` GPC);
  the ETA page itself says they "might not contain the recent documents structure". They are used only to
  prove the serialization algorithm, never as a builder template.
- `one-doc-serialized.json.txt` has no trailing newline; SHA-256 of its bytes is
  `d43fae25b02b7e466fa5aa39e5fa45c7d92661e5b0a0e7964e04783bff3c2651`.