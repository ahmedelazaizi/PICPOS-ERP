// FYA-A / d2: public keys that may verify fiscal-year activation codes.
//
// Public keys only. The matching private keys live outside the repository,
// encrypted with a passphrase (see tool/license/generate_fya_keypair.dart).
// Both slots are placeholders until the owner generates the pairs and sends the
// public halves: the verifier rejects every code while a slot is a placeholder.
// Do not ship a build with a placeholder.

/// Marker value meaning "no key provisioned for this kid".
const String kFyPublicKeyPlaceholder = 'REPLACE_WITH_FYA_PUBLIC_KEY';

/// `kid` -> Ed25519 public key, unpadded base64url (32 bytes).
/// kid 1 = primary, kid 2 = reserve (its private half is stored separately).
const Map<int, String> kFyActivationPublicKeys = {
  1: kFyPublicKeyPlaceholder,
  2: kFyPublicKeyPlaceholder,
};
