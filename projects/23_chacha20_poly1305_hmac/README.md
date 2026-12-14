# Project 23: Pure Assembly HMAC-SHA256 (RFC 4231)

Computes `HMAC-SHA256("Jefe", "what do ya want for nothing?")` using BMI2 `rorx` SHA-256 and AVX2 `vpcmpeqb` verification against the RFC 4231 vector.
