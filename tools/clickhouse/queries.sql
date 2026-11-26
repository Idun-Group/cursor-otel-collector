-- The prompts, with email and surface. LIMIT 1 BY removes duplicates:
-- Cursor can deliver the same log twice, with the same cursor.event.id.
SELECT Timestamp,
       ResourceAttributes['cursor.user.email'] AS email,
       ResourceAttributes['cursor.surface']    AS surface,
       Body                                    AS prompt
FROM cursor_otel.otel_logs
WHERE if(EventName != '', EventName, LogAttributes['event.name']) = 'cursor.conversation.user_message'
ORDER BY Timestamp DESC
LIMIT 1 BY LogAttributes['cursor.event.id']
LIMIT 20;

-- Tokens per person and per type: sum of the deltas.
SELECT ResourceAttributes['cursor.user.email'] AS email,
       Attributes['cursor.token.type']         AS type,
       sum(Value)                              AS tokens
FROM cursor_otel.otel_metrics_sum
WHERE MetricName = 'cursor.token.usage'
GROUP BY email, type
ORDER BY email, type;
