# AgentOps implementation decisions

## Sprint 3, Step 3.6

- The Requirements tab replaces the standard requirement navigation item in AgentOps. Step 3.6 reuses AgentOps_Access and the five objects implemented so far. The master plan reserves AI_Approval__c for Sprint 4 and AI_Project__c for Sprint 5. No standalone preview component existed. The workspace renders the service's restricted preview directly.
- Draft persistence and launch have separate commit boundaries so a failed launch preserves the user's edits. Submission and first enqueue share one transaction. The client disables actions during requests. Server checks combine revision comparison under lock, lifecycle eligibility and the existing unique active key. This prevents overlapping runs for a requirement. Independent new drafts with identical text are allowed.
- Retry preserves original submission attribution and the workflow reference. An unavailable version cannot start a new attempt. Create a new draft to change the requirement or choose another version. Check provider usage before retrying an uncertain outcome.
- Search returns the newest 50 matching records. The selector loads up to 500 active published workflows. History shows the latest 25 visible runs. Refresh to update status and elapsed duration. Unsaved edits retained in page memory do not survive closing the browser.
- Run monitoring remains Step 3.7. The current workspace links to standard AI Run records. It does not poll or present step-level diagnostics.
