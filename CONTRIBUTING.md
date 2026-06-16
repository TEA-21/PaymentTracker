# Contributing to PaymentTracker

Thank you for your interest in contributing! This document outlines the process for contributing to this project.

## Table of Contents

- [Code of Conduct](#code-of-conduct)
- [Getting Started](#getting-started)
- [Development Setup](#development-setup)
- [How to Contribute](#how-to-contribute)
- [Commit Message Convention](#commit-message-convention)
- [Pull Request Guidelines](#pull-request-guidelines)
- [Security Vulnerabilities](#security-vulnerabilities)

---

## Code of Conduct

Please be respectful and constructive in all interactions. We follow the [Contributor Covenant](https://www.contributor-covenant.org/) Code of Conduct.

---

## Getting Started

1. **Fork** the repository on GitHub.
2. **Clone** your fork locally:
   ```bash
   git clone https://github.com/<your-username>/PaymentTracker.git
   cd PaymentTracker
   ```
3. **Add upstream** remote:
   ```bash
   git remote add upstream https://github.com/<original-owner>/PaymentTracker.git
   ```

---

## Development Setup

Follow the [Quick Start](README.md#quick-start) section in the README to get each component running locally.

**Keep your fork up to date:**
```bash
git fetch upstream
git rebase upstream/main
```

---

## How to Contribute

### Reporting Bugs

Open a [GitHub Issue](../../issues/new) with:
- A clear, descriptive title.
- Steps to reproduce.
- Expected vs actual behavior.
- Device / OS / Flutter version where relevant.
- Log output (sanitised of any personal data).

### Suggesting Features

Open an issue with the label `enhancement`. Describe:
- The problem your feature solves.
- A proposed implementation approach (optional but appreciated).

### Submitting Code

1. Create a feature branch from `main`:
   ```bash
   git checkout -b feat/your-feature-name
   ```
2. Make your changes.
3. Ensure all tests pass:
   ```bash
   # Backend
   npm run typecheck

   # Flutter
   flutter analyze
   flutter test
   ```
4. Commit using the [Conventional Commits](#commit-message-convention) format.
5. Push and open a pull request against `main`.

---

## Commit Message Convention

This project uses [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <short description>

[optional body]

[optional footer]
```

**Types:**
| Type | When to use |
|---|---|
| `feat` | A new feature |
| `fix` | A bug fix |
| `docs` | Documentation changes only |
| `style` | Formatting, missing semicolons, etc. |
| `refactor` | Code change that is neither a fix nor a feature |
| `test` | Adding or fixing tests |
| `chore` | Build scripts, dependencies, tooling |
| `security` | Security-related changes |

**Scopes:** `backend`, `mobile`, `desktop`, `prisma`, `ci`, `docs`

**Examples:**
```
feat(mobile): add retry backoff for failed ingest uploads
fix(backend): handle Prisma P2025 not-found on PATCH endpoint
docs: add Ollama setup instructions to README
security(mobile): store IV alongside ciphertext in upload envelope
```

---

## Pull Request Guidelines

- **One concern per PR** — keep PRs focused and easy to review.
- **Reference issues** — link any related issue with `Closes #123`.
- **Write tests** — for bug fixes, add a test that would have caught the bug.
- **Update docs** — update the README if your change affects setup or usage.
- **No secrets** — never commit `.env` files, API keys, or encryption keys.
- **No database files** — never commit `.db` / `.sqlite` files.

A maintainer will review your PR and may request changes before merging.

---

## Security Vulnerabilities

**Do not open a public issue for security vulnerabilities.**

Please report security issues privately by emailing the maintainers or using GitHub's [private vulnerability reporting](../../security/advisories/new) feature.

Include:
- A description of the vulnerability.
- Steps to reproduce.
- The potential impact.
- Any suggested fix (optional).

We aim to acknowledge reports within **48 hours** and provide a patch within **7 days** for critical issues.
