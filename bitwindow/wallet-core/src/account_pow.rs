//! Proof of work for a new web account.

use argon2::{Algorithm, Argon2, Block, Params, Version};
use serde::Deserialize;

use crate::error::Error;

/// A web.v1.Challenge, with the Argon2id parameters of the server.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AccountChallenge {
    #[serde(with = "serde_bytes")]
    pub nonce: Vec<u8>,
    pub difficulty_bits: u32,
    pub memory_kib: u32,
    pub iterations: u32,
    pub parallelism: u32,
    pub hash_bytes: u32,
}

fn leading_zero_bits(hash: &[u8]) -> u32 {
    let mut bits = 0;
    for byte in hash {
        if *byte != 0 {
            return bits + byte.leading_zeros();
        }
        bits += 8;
    }
    bits
}

/// First counter in `start..start + count` whose
/// Argon2id(nonce || counter as u64 BE, salt = nonce) starts with `difficulty_bits` zero bits.
pub fn account_pow_counter(
    challenge: &AccountChallenge,
    start: u64,
    count: u64,
) -> Result<Option<u64>, Error> {
    let params = Params::new(
        challenge.memory_kib,
        challenge.iterations,
        challenge.parallelism,
        Some(challenge.hash_bytes as usize),
    )
    .map_err(|_| Error::AccountPowParams)?;
    if challenge.difficulty_bits > challenge.hash_bytes * 8 {
        return Err(Error::AccountPowParams);
    }
    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, params.clone());
    let mut memory = vec![Block::default(); params.block_count()];
    let mut password = challenge.nonce.clone();
    password.extend_from_slice(&[0; 8]);
    let at = challenge.nonce.len();
    let mut hash = vec![0; challenge.hash_bytes as usize];
    for counter in start..start.saturating_add(count) {
        password[at..].copy_from_slice(&counter.to_be_bytes());
        argon2
            .hash_password_into_with_memory(&password, &challenge.nonce, &mut hash, &mut memory)
            .map_err(|_| Error::AccountPowParams)?;
        if leading_zero_bits(&hash) >= challenge.difficulty_bits {
            return Ok(Some(counter));
        }
    }
    Ok(None)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn challenge(difficulty_bits: u32) -> AccountChallenge {
        AccountChallenge {
            nonce: vec![7; 16],
            difficulty_bits,
            memory_kib: 64,
            iterations: 1,
            parallelism: 1,
            hash_bytes: 32,
        }
    }

    #[test]
    fn finds_a_counter_with_the_zero_bits() {
        let c = challenge(6);
        let counter = account_pow_counter(&c, 0, 10_000).unwrap().unwrap();
        let mut password = c.nonce.clone();
        password.extend_from_slice(&counter.to_be_bytes());
        let mut hash = [0; 32];
        Argon2::new(
            Algorithm::Argon2id,
            Version::V0x13,
            Params::new(64, 1, 1, Some(32)).unwrap(),
        )
        .hash_password_into(&password, &c.nonce, &mut hash)
        .unwrap();
        assert!(leading_zero_bits(&hash) >= 6);
        assert_eq!(account_pow_counter(&c, 0, counter).unwrap(), None);
    }

    #[test]
    fn refuses_bad_params() {
        assert!(account_pow_counter(&challenge(257), 0, 1).is_err());
        let mut c = challenge(1);
        c.memory_kib = 1;
        assert!(account_pow_counter(&c, 0, 1).is_err());
    }

    #[test]
    fn counts_leading_zero_bits() {
        assert_eq!(leading_zero_bits(&[0, 0x10, 0xff]), 11);
        assert_eq!(leading_zero_bits(&[0, 0]), 16);
        assert_eq!(leading_zero_bits(&[0x80]), 0);
    }
}
