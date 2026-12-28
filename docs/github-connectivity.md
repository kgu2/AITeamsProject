# GitHub connection setup and verification

Repeat in each target org after deployment. Metadata includes the principal and header formula. The principal's secret must be populated in Setup.

1. In GitHub, create an expiring fine-grained personal access token for the intended resource owner. Select only the repository to verify. Keep repository Metadata read-only and grant no write permissions. Complete any organization approval before testing.
2. In Creative, open Setup → Named Credentials → External Credentials → AgentOps GitHub External. In Principals, open the row menu for `GitHub_Principal` and choose Edit.
3. Under Authentication Parameters click Add. Set Name to `Token` (case-sensitive) and Value to the raw token without quotes, spaces or a Bearer prefix. Save. For rotation edit the existing value, verify the replacement and revoke the old token.
4. Under Named Credentials confirm AgentOps GitHub is enabled for callouts, points to `https://api.github.com` and uses AgentOps GitHub External. Allow Formulas in HTTP Header must be on and Generate Authorization Header off.
5. In Setup → Permission Sets → AgentOps Access, confirm External Credential Principal Access includes `AgentOps_GitHub_External-GitHub_Principal`. Verify the executing user has the set via Manage Assignments. Review existing assignees because they share one GitHub identity and quota. Keep tokens out of code, logs, tickets and chat.

## Execute Anonymous

In Developer Console → Debug → Open Execute Anonymous Window, replace both placeholders and execute with Open Log selected. Filter for USER_DEBUG.

```apex
System.debug(JSON.serialize(AIGitHubConnection.verifyUser()));
System.debug(JSON.serialize(AIGitHubConnection.verifyRepository('OWNER', 'REPO')));
```

Require HTTP 200 and outcome OK for both, with the expected GitHub login and owner/repository in identity. Prefer a private repository to demonstrate scoped access. A public repository can be read anonymously. These checks establish no write privileges.

- INVALID_REPOSITORY indicates invalid path segments. Supply names only.
- CALLOUT_FAILED means no usable response. Check principal access, token parameter, endpoint enablement and network availability.
- UNAUTHORIZED (401) indicates rejected credentials. Check expiration and revocation.
- FORBIDDEN (403) warrants checking repository grants and organization policies. NOT_FOUND_OR_HIDDEN (404) can also indicate missing private access.
- RATE_LIMITED (429 or a 403 with rate-limit signals) requires waiting for GitHub's limit to clear. No automatic retries occur.
- HTTP_ERROR covers other statuses including redirects. Use the canonical repository name. INVALID_RESPONSE means the expected identity could not be confirmed.

See [Salesforce custom authentication](https://help.salesforce.com/s/articleView?id=sf.nc_create_edit_custom_auth_ext_cred.htm&language=en_US&type=5) and [GitHub REST limits](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api).
