public with sharing class AIRepositoryPolicy {
  private static final Set<String> restricted = new Set<String>{
    '.ssh',
    '.aws',
    '.git',
    '.gnupg',
    '.azure',
    '.kube',
    '.docker',
    '.npmrc',
    '.pypirc',
    '.netrc',
    'id_rsa',
    'id_ed25519',
    'id_ecdsa',
    'id_dsa',
    'credentials',
    'credentials.json',
    'secrets.json',
    'service-account.json',
    'auth.json',
    'application_default_credentials.json',
    'kubeconfig',
    'terraform.tfstate'
  };
  public static Boolean blocked(String path) {
    if (String.isBlank(path))
      return true;
    for (String part : path.toLowerCase().split('/')) {
      if (
        restricted.contains(part) ||
        part.startsWith('.env') ||
        part.startsWith('credentials.') ||
        part.startsWith('secrets.') ||
        Pattern.matches(
          '.*\\.(pem|key|p12|pfx|jks|keystore|kdbx|tfstate|env|pgp|gpg)',
          part
        )
      )
        return true;
    }
    return false;
  }
  public static Boolean sensitive(String value) {
    if (String.isBlank(value))
      return false;
    return AIExecutionContext.containsSecret(value) ||
      AIExecutionContext.matchesSensitive(
        value,
        Pattern.compile(
          '(?i)-----BEGIN [A-Z0-9 ]{0,40}PRIVATE KEY|github_pat_|gh[pousr]_[a-z0-9]{20,}|(?:AKIA|ASIA)[A-Z0-9]{16}|authorization\\s*[:=]\\s*(?:basic|bearer)|(?:secret_access_key|private_key|refresh_token|auth_token)\\s*[:=]\\s*\\S'
        ),
        true
      );
  }
}
