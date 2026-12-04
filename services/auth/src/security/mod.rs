pub mod contact_email_code;
pub mod password_hasher;
pub mod recovery_code;
pub mod registration_code;
pub mod verification_code;

pub(crate) const RANDOM_TOKEN_BYTES: usize = 32;
pub(crate) const ENCODED_RANDOM_TOKEN_CHARACTERS: usize = 43;
