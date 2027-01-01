# Security

Report vulnerabilities privately with [GitHub's advisory form](https://github.com/canhta/WristNote/security/advisories/new). Do not open a public issue.

Only `main` is supported; WristNote is not released yet.

In scope:

- The OpenAI key, or a webhook's address or token, leaving the iPhone Keychain for anywhere but its own service, or showing up in the UI, logs or the Watch.
- Audio kept longer than the retention setting, or left on the Watch. A Recording still missing part of its audio is kept for up to 30 days after it was recorded, so the rest can complete its Note.
- Transcript, audio or Note content in logs.
- Data sent anywhere before the Wearer agreed.

Leave real keys and recordings out of the report.
