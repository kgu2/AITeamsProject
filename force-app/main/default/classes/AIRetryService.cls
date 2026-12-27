public class AIRetryService {
  public static Integer retryAfter(String header) {
    if (String.isBlank(header))
      return 0;
    try {
      if (header.isNumeric())
        return Math.min(Integer.valueOf(header), 86400);
      List<String> parts = header.trim().split(' +');
      Integer month =
        'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'
          .split(' ')
          .indexOf(parts[2]) + 1;
      Datetime target = Datetime.valueOfGmt(
        parts[3] + '-' + month + '-' + parts[1] + ' ' + parts[4]
      );
      return Math.max(
        0,
        Integer.valueOf((target.getTime() - System.now().getTime()) / 1000) + 1
      );
    } catch (Exception ignored) {
      return header.isNumeric() ? 86400 : 0;
    }
  }
  public static Boolean transientCode(String code) {
    return new Set<String>{
        'HTTP_429',
        'HTTP_500',
        'HTTP_502',
        'HTTP_503',
        'HTTP_504',
        'CONNECT_FAILED'
      }
      .contains(code);
  }
  public static Datetime eligible(
    AINodeResult r,
    Integer attempt,
    Integer maxRetries
  ) {
    if (
      r.fatal ||
      r.status != 'Failed' ||
      !transientCode(r.metadata.get('errorCode')) ||
      attempt > maxRetries
    )
      return null;
    Integer delay = 60;
    for (Integer i = 1; i < attempt && delay < 3600; i++)
      delay = Math.min(3600, delay * 2);
    return System.now()
      .addSeconds(
        Math.max(delay, Integer.valueOf(r.metadata.get('retryAfter') ?? '0'))
      );
  }
}
