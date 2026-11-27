SELECT
  invoice.month AS mes,
  IFNULL((SELECT value FROM UNNEST(project.labels) WHERE key = 'team'), 'sin-equipo') AS equipo,
  project.id AS proyecto,
  service.description AS servicio,
  sku.description AS sku,
  CASE
    WHEN REGEXP_CONTAINS(LOWER(sku.description), r'\btpu') THEN 'tpu'
    ELSE REGEXP_EXTRACT(LOWER(sku.description), r'nvidia (?:tesla )?([a-z][0-9]+[a-z0-9]*)')
  END AS acelerador,
  REGEXP_EXTRACT(LOWER(sku.description), r'(gemini [0-9.]+ [a-z-]+|gemma|llama|mistral|claude)') AS modelo,
  currency AS moneda,
  SUM(cost) AS costo,
  SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) AS c), 0)) AS creditos,
  SUM(cost) + SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) AS c), 0)) AS costo_neto
FROM `${tabla}`
GROUP BY mes, equipo, proyecto, servicio, sku, acelerador, modelo, moneda
