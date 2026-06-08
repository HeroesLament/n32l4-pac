#![allow(non_camel_case_types)]
#![allow(non_snake_case)]
#![no_std]

mod generic;
pub use self::generic::*;

#[cfg(feature = "n32l403")]
pub mod n32l403;

#[cfg(feature = "n32l406")]
pub mod n32l406;
