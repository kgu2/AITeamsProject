@IsTest
private class PromptTemplateServiceTest {
  @IsTest
  static void resolvesOriginalSlotsOnly() {
    String literal = '{"path":"C:\\\\tmp","cost":"$1","v":"{{b}}"}';
    Assert.areEqual(
      '  ' + literal + '\nB' + literal + '  ',
      PromptTemplateService.resolve(
        '  {{a_1}}\n{{b}}{{a_1}}  ',
        new Map<String, String>{
          'a_1' => literal,
          'b' => 'B',
          'unused' => 'ignored'
        }
      )
    );
  }

  @IsTest
  static void preservesNonTemplates() {
    for (
      String input : new List<String>{ null, '', ' \n ', 'plain', '{{x + y}}' }
    ) {
      Assert.areEqual(input, PromptTemplateService.resolve(input, null));
    }
  }

  @IsTest
  static void rejectsMissingAndNullValues() {
    for (
      Map<String, String> vars : new List<Map<String, String>>{
        null,
        new Map<String, String>(),
        new Map<String, String>{ 'name' => null }
      }
    ) {
      try {
        PromptTemplateService.resolve('{{name}}', vars);
        Assert.fail('Expected missing variable');
      } catch (LLMException ex) {
        Assert.areEqual('Missing template variable: name.', ex.getMessage());
      }
    }
  }
}
