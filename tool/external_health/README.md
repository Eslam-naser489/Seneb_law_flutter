# Seneb login readiness

The scheduled workflow runs on GitHub-hosted Ubuntu at minutes 08, 23, 38 and 53 UTC and can also be dispatched from Actions on main. No Windows task, customer data, new service credential or local computer is needed. Only repository contents read and issue write are requested. It uses the existing publishable client key only with the fixed project, without redirects.

The monitor checks connectivity, the expected missing-key challenge on the project gateway, Auth health, and Google/email provider settings. It does not sign in, send OTPs, exercise OAuth or certify the database. The external connectivity probe alone does not trigger a project incident when project checks pass. Timeouts and transient failures have bounded backoff. An incident means readiness could not be verified, including possible runner connectivity trouble.

A bot-owned open issue with a specific marker persists incident state. Leave that issue open until recovery. The workflow posts one owner mention when opening it, then another on recovery and closes it. Manually closing the issue resets state. No alerts are sent for an initial healthy reading. GitHub Mobile needs direct mentions enabled and OS push permission. The optional owner-only manual test posts one public test issue and closes it. Do not select it for routine dispatch.

If a scheduled job never starts, GitHub is down or the token cannot write issues, this workflow cannot deliver the alert. Check Actions periodically. Public scheduled workflows can be disabled after 60 days of repository inactivity and scheduling may be delayed. The local monitor is independent.

Tests: python3 -B tool/external_health/test_monitor.py (mock requests). Run pwsh -NoProfile -File tool/external_health/probe.ps1 for a read-only live check.
