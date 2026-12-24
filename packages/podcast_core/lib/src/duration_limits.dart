/// Longest duration accepted from untrusted input (100 years), in seconds.
///
/// Compare against this before converting to milliseconds or a [Duration]:
/// both use 64-bit integers that wrap on larger values.
const maxMediaSeconds = 100 * 365 * 24 * 60 * 60;
