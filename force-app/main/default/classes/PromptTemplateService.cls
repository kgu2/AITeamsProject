public with sharing class PromptTemplateService {
  private static final Pattern SLOT = Pattern.compile(
    '\\{\\{([A-Za-z_][A-Za-z0-9_]*)\\}\\}'
  );

  public static String resolve(String template, Map<String, String> variables) {
    if (String.isBlank(template))
      return template;

    Matcher slots = SLOT.matcher(template);
    List<String> parts = new List<String>();
    Integer cursor = 0;
    while (slots.find()) {
      String key = slots.group(1);
      String value = variables?.get(key);
      if (value == null)
        throw new LLMException('Missing template variable: ' + key + '.');
      parts.add(template.substring(cursor, slots.start()));
      parts.add(value);
      cursor = slots.end();
    }
    parts.add(template.substring(cursor));
    return String.join(parts, '');
  }
}
