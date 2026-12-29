# Security Policy

## Reporting a Vulnerability

If you find a security vulnerability in Cairn, please report it responsibly. Do not open a public issue.

What the app reads, where it stores it, and what leaves the Mac is described in [Privacy and security](docs/privacy.md).

### Preferred: GitHub Security Advisories

1. Go to the [Security Advisories page](https://github.com/AlexmChadwick/cairn/security/advisories/new)
2. Click "Report a vulnerability"
3. Fill in the details

This keeps the report private until a fix is released. If the issue also affects OpenUsage, report it
to the [upstream project](https://github.com/robinebers/openusage/security) as well.

## What to Include

- Description of the vulnerability
- Steps to reproduce
- Affected versions
- Impact assessment (what can an attacker do?)

## Response Timeline

- Acknowledgment within 48 hours
- Assessment and plan within 7 days
- Fix released as soon as practical, depending on severity

## Scope

The following are in scope:

- The Cairn desktop application
- The built-in providers (credential handling, API calls)
- Build and release infrastructure

The following are out of scope:

- Third-party provider APIs (report to the provider directly)
- Social engineering attacks
- Denial of service attacks

## Supported Versions

Only the latest release is supported with security updates.
