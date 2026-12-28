<div align="center">
  <img src="assets/images/logo.jpeg" alt="Seneb Law logo" width="112" />
  <h1>Seneb Law | سينب للمحاماة</h1>
  <p><strong>Legal Office Management System</strong></p>
  <p>An Arabic-first, offline-first Flutter application for managing law office workflows on Android and Windows.</p>
  <p><code>Flutter</code> · <code>Dart</code> · <code>BLoC</code> · <code>Drift / SQLite</code></p>
</div>

## Project Demo | العرض التوضيحي

<div align="center">
  <a href="docs/demo/seneb-law-demo.mp4"><img src="docs/demo/preview.jpg" alt="Watch the Seneb Law walkthrough" width="850" /></a>
  <p><a href="docs/demo/seneb-law-demo.mp4"><strong>▶ Watch the full walkthrough (3:33)</strong></a></p>
  <p>Arabic walkthrough using illustrative data and simulated workflows.</p>
</div>

## Overview

Seneb Law helps legal offices organize their daily work in a single workspace, from client intake and case tracking to court schedules, financial records, and office reports. It brings the core workflows together in an Arabic right-to-left interface designed for lawyers and their teams.

## Key Features

| Module | Capabilities |
| --- | --- |
| Clients | Client profiles, linked cases, and quick search |
| Cases | Case tracking, assignments, filtering, and notes |
| Court sessions | Daily court roll, session decisions, and appointment reminders |
| Documents | Word templates, document review, and file organization |
| Finance | Fee agreements, installment schedules, client statements, and office treasury |
| Reports | PDF reports, printing, and office branding |
| Office team | Lawyer assignments and workload overview |
| Data management | Local storage, backup workflows, and protected synchronization |

## Technical Stack

- **Frontend:** Flutter and Dart, Android and Windows
- **State management:** flutter_bloc and Equatable
- **Navigation:** GoRouter
- **Local persistence:** Drift, SQLite and SQLite3 Multiple Ciphers
- **Documents and reporting:** PDF generation, printing, file management and Word templates
- **Localization:** Arabic right-to-left layout and Flutter localization
- **Security:** Platform secure storage and cryptographic utilities

## Architecture

The project uses a feature-first structure with presentation, domain, and data layers where applicable, alongside shared services and utilities.

```text
lib/
├── app/          # Application configuration and theme
├── core/         # Database, storage, security and shared utilities
├── features/     # Independent business modules
└── l10n/         # Localization resources
```

## Developer

Developed by **Eslam Nasser Ibrahim** — Flutter Developer.

**FLASH SOLY** · Software development & digital solutions

---

<div dir="rtl">

سينب للمحاماة نظام لإدارة مكاتب المحاماة، يجمع إدارة الموكلين والقضايا والجلسات والمستندات والحسابات المالية والتقارير في تطبيق واحد بواجهة عربية.

</div>
