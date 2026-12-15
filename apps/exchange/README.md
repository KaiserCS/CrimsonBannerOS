# Send a proposed quota to Council

Use one signed file per product so the council can decide each motion under its own rules.
The file is readable by anyone who receives it. Share it over an appropriate channel.

1. The planner needs a default GnuPG signing key. The secretary needs the corresponding
   public key in their local GnuPG keyring. Agree on the full signing fingerprint through
   a separate trusted channel. For a signing subkey, compare the subkey fingerprint
   shown by `gpg --list-keys --with-subkey-fingerprint`. Keep private keys private.
2. In Planner's advanced view, open **Plan**, find the undecided product and choose
   **Export for Council**. Review the exact amount and unit, sign and choose a new
   filename. Planner checks the report ledger and leaves the decision open.
3. In Council, open **Proposals** and choose **Import from Planner**. Select the
   `.quota` file. Council verifies the signature locally. Check the full signing
   fingerprint against the agreed one and the figures against the current plan.
   Cancel if the key is unfamiliar, the proposal is obsolete or the plan is unclear.
4. **Submit proposal** creates a pending motion. Council records the fingerprint,
   ledger reference and SHA-256 digest of the proposal. Keep the original signed file
   for later verification. The organisation file stores the motion and references.
5. Use Council's usual meeting or authority process. Recording the decision back in
   Planner is still manual. Council member votes and Planner's council quorum are
   different counts.

The version 1 record has eight newline-terminated UTF-8 lines. They hold the format
identifier, plan name, period, product ID, product name, unit, quantity and report
ledger hash. An ASCII-armoured detached OpenPGP signature follows in the same file.
The ledger hash identifies the report chain. It does not certify the calculation,
prove freshness or give the signer authority. Council rejects the same record a
second time, even after reopening the organisation. A revised record needs fresh review.

Run `sh apps/exchange/test.sh` at the repository root with both apps' build dependencies
and GnuPG installed. The test uses a temporary keyring and the example economy.
