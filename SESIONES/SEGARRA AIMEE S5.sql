/*================================================================
SESION 5 — ToDo
By: Aimee Segarra
===================================================================
*/

/*
TO-DO 1 — Perfil y cardinalidad de las fuentes
Construye cuatro consultas independientes, una por tabla:
- Partidos: cantidad de filas y partidos distintos.
- EstadisticasPartido: cantidad de filas y partidos distintos.
- Tiros: cantidad de filas, partidos distintos y tiros promedio por partido.
- Incidentes: cantidad de filas, partidos distintos e incidentes promedio
  por partido.
Resultado esperado: cuatro resultados que permitan clasificar las
relaciones con Partidos como 1:1 o 1:N.
*/
SELECT COUNT(*) as filas, COUNT(DISTINCT event_id) as partidos_distintos
FROM Partidos

SELECT COUNT(*) as filas, COUNT(DISTINCT event_id) as partidos_distintos
FROM EstadisticasPartido

SELECT
    COUNT(*) AS filas,
    COUNT(DISTINCT event_id) AS partidos_distintos,
    COUNT(*) * 1.0 / NULLIF(COUNT(DISTINCT event_id), 0) AS tiros_promedio_por_partido
FROM Tiros

SELECT
    COUNT(*) AS filas,
    COUNT(DISTINCT event_id) AS partidos_distintos,
    COUNT(*) * 1.0 / NULLIF(COUNT(DISTINCT event_id), 0) AS incidentes_promedio_por_partido
FROM Incidentes

/*
TO-DO 2 — Dominio territorial y producción ofensiva reportada
Relaciona Partidos con EstadisticasPartido mediante INNER JOIN.
Devuelve una fila por partido con:
- event_id, fecha, selección local y visitante;
- marcador;
- posesión de ambos equipos;
- pases de ambos equipos;
- tiros reportados de ambos equipos;
- goles esperados de ambos equipos;
- diferencia absoluta de posesión;
- diferencia absoluta de goles esperados.
Ordena de mayor a menor diferencia de posesión y, en caso de empate,
de mayor a menor diferencia de goles esperados. Limita a 15 filas.
Valida que el número de filas coincida con el número de partidos distintos.
*/
SELECT TOP 15
    p.event_id,
    p.event_date,
    p.home_team,
    p.away_team,
    p.home_score,
    p.away_score,
    e.home_ball_possession,
    e.away_ball_possession,
    e.home_passes,
    e.away_passes,
    e.home_total_shots,
    e.away_total_shots,
    e.home_expected_goals,
    e.away_expected_goals,
    ABS(e.home_ball_possession - e.away_ball_possession) AS diferencia_posesion,
    ABS(e.home_expected_goals - e.away_expected_goals) AS diferencia_xg
FROM Partidos p
INNER JOIN EstadisticasPartido e
    ON p.event_id = e.event_id
ORDER BY diferencia_posesion DESC, diferencia_xg DESC
 
/*
TO-DO 3 — Efecto analítico de ON y WHERE
Escribe dos consultas con Partidos como tabla izquierda y
EstadisticasPartido como tabla derecha.
Consulta A:
- usa LEFT JOIN;
- coloca e.home_ball_possession >= 55 dentro de ON;
- muestra event_id, equipos y posesión local.
Consulta B:
- usa el mismo LEFT JOIN;
- coloca e.home_ball_possession >= 55 dentro de WHERE.
Después, crea una consulta de conteo para cada versión. Compara:
- filas totales;
- partidos distintos;
- valores NULL en home_ball_possession.
*/

-- Consulta A
SELECT
    p.event_id,
    p.home_team,
    p.away_team,
    e.home_ball_possession
FROM Partidos p
LEFT JOIN EstadisticasPartido e
    ON p.event_id = e.event_id
    AND e.home_ball_possession >= 55
 
-- Consulta B
SELECT
    p.event_id,
    p.home_team,
    p.away_team,
    e.home_ball_possession
FROM Partidos p
LEFT JOIN EstadisticasPartido e
    ON p.event_id = e.event_id
WHERE e.home_ball_possession >= 55
 
-- Conteo Consulta A
SELECT
    COUNT(*) AS filas_totales,
    COUNT(DISTINCT p.event_id) AS partidos_distintos,
    SUM(CASE WHEN e.home_ball_possession IS NULL THEN 1 ELSE 0 END) AS nulos_posesion
FROM Partidos p
LEFT JOIN EstadisticasPartido e
    ON p.event_id = e.event_id
    AND e.home_ball_possession >= 55
 
-- Conteo Consulta B
SELECT
    COUNT(*) AS filas_totales,
    COUNT(DISTINCT p.event_id) AS partidos_distintos,
    SUM(CASE WHEN e.home_ball_possession IS NULL THEN 1 ELSE 0 END) AS nulos_posesion
FROM Partidos p
LEFT JOIN EstadisticasPartido e
    ON p.event_id = e.event_id
WHERE e.home_ball_possession >= 55
 
/* Escribe como comentario por qué los resultados no representan la misma
población de análisis:

En la Consulta A, el filtro está en el ON, así que solo afecta CÓMO
se empareja EstadisticasPartido con cada partido, los partidos que NO
cumplen la condición igual aparecen, pero con e.home_ball_possession en NULL (LEFT JOIN conserva todos los
partidos de Partidos). Por eso su COUNT(*) es igual al total de
partidos y sigue habiendo NULLs.

En la Consulta B, el filtro está en el WHERE, que se evalúa DESPUÉS
del JOIN sobre el resultado ya combinado, al pedir
home_ball_possession >= 55, cualquier fila con NULL en esa columna
(partidos sin match o con posesión menor a 55) queda eliminada.
Esto convierte de facto el LEFT JOIN en un INNER JOIN, y el resultado
representa solo el subconjunto de partidos con posesión local alta,
no la población completa de partidos.
*/


/*
TO-DO 4 — Intensidad de tiro por partido
Relaciona Partidos con Tiros mediante LEFT JOIN. Devuelve una fila por
partido con:
- event_id y equipos;
- cantidad total de tiros observados;
- tiros del equipo local;
- tiros del equipo visitante;
- xG total, xG local y xG visitante;
- cantidad de tiros a puerta, usando xgot informado como criterio.
Conserva únicamente partidos con al menos 20 tiros observados y ordena
de mayor a menor xG total. Valida que el resultado tenga una fila por
event_id.
*/
SELECT p.event_id,
       p.home_team,
       p.away_team,
       COUNT(t.sequence) AS tiros_observados,
       SUM(CASE WHEN t.home = 1 THEN 1 ELSE 0 END) AS tiros_locales,
       SUM(CASE WHEN t.home = 0 THEN 1 ELSE 0 END) AS tiros_visitantes,
       SUM(COALESCE(t.xg, 0)) AS xg_total,
       SUM(CASE WHEN t.home = 1 THEN COALESCE(t.xg, 0) ELSE 0 END)
           AS xg_local,
       SUM(CASE WHEN t.home = 0 THEN COALESCE(t.xg, 0) ELSE 0 END)
           AS xg_visitante,
       SUM(CASE WHEN t.xgot IS NOT NULL THEN 1 ELSE 0 END)
           AS tiros_a_puerta
FROM dbo.Partidos AS p
LEFT JOIN dbo.Tiros AS t
    ON p.event_id = t.event_id
GROUP BY p.event_id, p.home_team, p.away_team
HAVING COUNT(t.sequence) >= 20
ORDER BY xg_total DESC

/*
TO-DO 5 — Perfil de incidentes por partido
Relaciona Partidos con Incidentes mediante LEFT JOIN. Devuelve una fila
por partido con:
- event_id y equipos;
- cantidad total de incidentes;
- cantidad de goles;
- cantidad de tarjetas;
- cantidad de sustituciones;
- incidentes del equipo local;
- incidentes del equipo visitante.
Usa la columna i.type para clasificar el incidente y i.is_home para el
lado del equipo. Ordena de mayor a menor cantidad total de incidentes.
*/
SELECT
    p.event_id,
    p.home_team,
    p.away_team,
    COUNT(i.sequence) AS incidentes_totales,
    SUM(CASE WHEN i.type = 'goal' THEN 1 ELSE 0 END) AS goles,
    SUM(CASE WHEN i.type = 'card' THEN 1 ELSE 0 END) AS tarjetas,
    SUM(CASE WHEN i.type = 'substitution' THEN 1 ELSE 0 END) AS sustituciones,
    SUM(CASE WHEN i.is_home = 1 THEN 1 ELSE 0 END) AS incidentes_local,
    SUM(CASE WHEN i.is_home = 0 THEN 1 ELSE 0 END) AS incidentes_visitante
FROM dbo.Partidos AS p
LEFT JOIN dbo.Incidentes AS i
    ON p.event_id = i.event_id
GROUP BY
    p.event_id,
    p.home_team,
    p.away_team
ORDER BY incidentes_totales DESC

/*
TO-DO 6 — Tablero integrado de rendimiento ofensivo
Usa Partidos como tabla principal y agrega, mediante LEFT JOIN:
- EstadisticasPartido, relación 1:1;
- Tiros, relación 1:N.
Devuelve una fila por partido con marcador, posesión, pases, tiros
reportados por el proveedor, tiros observados en Tiros, xG observado y
tiros a puerta. Usa MAX para las métricas de EstadisticasPartido que se
repiten después de unir Tiros. Muestra los 10 partidos con mayor xG
observado.
*/
SELECT TOP 10
    p.event_id,
    p.home_team,
    p.away_team,
    p.home_score,
    p.away_score,
    MAX(e.home_ball_possession) AS home_ball_possession,
    MAX(e.away_ball_possession) AS away_ball_possession,
    MAX(e.home_passes) AS home_passes,
    MAX(e.away_passes) AS away_passes,
    MAX(e.home_total_shots) AS tiros_reportados_local,
    MAX(e.away_total_shots) AS tiros_reportados_visitante,
    COUNT(t.sequence) AS tiros_observados,
    SUM(COALESCE(t.xg, 0)) AS xg_observado,
    SUM(CASE WHEN t.xgot IS NOT NULL THEN 1 ELSE 0 END) AS tiros_a_puerta
FROM dbo.Partidos AS p
LEFT JOIN dbo.EstadisticasPartido AS e
    ON p.event_id = e.event_id
LEFT JOIN dbo.Tiros AS t
    ON p.event_id = t.event_id
GROUP BY
    p.event_id,
    p.home_team,
    p.away_team,
    p.home_score,
    p.away_score
ORDER BY xg_observado DESC