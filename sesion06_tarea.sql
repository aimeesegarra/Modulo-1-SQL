-- By: Aimee Segarra
/*
Ejercicio 1 — Obligatorio
Alta producción ofensiva y baja conversión
Complejidad: media-alta
Peso sugerido: 50 %

La dirección técnica quiere identificar partidos en los que existió una producción ofensiva importante, 
pero los goles convertidos fueron inferiores al xG generado.

Construye un resultado con una fila por partido que incluya:

event_id;
fecha;
selección local y visitante;
marcador;
cantidad total de tiros;
cantidad de tiros a puerta;
xG acumulado;
goles totales;
diferencia entre goles y xG.
Conserva solamente los partidos que cumplan simultáneamente estas condiciones:

El partido tiene al menos un tiro a puerta.
El xG acumulado del partido es superior al promedio de xG del torneo.
Los goles totales son inferiores al xG acumulado.
Para este ejercicio, considera que un tiro a puerta es un registro de dbo.Tiros cuyo type sea goal o save:

WHERE type IN ('goal', 'save')
Requisitos técnicos
La solución debe utilizar:

una CTE llamada resumen_tiros;
COUNT(*) para total de tiros;
COUNT(CASE WHEN type IN ('goal', 'save') THEN 1 END) para tiros a puerta;
SUM(COALESCE(xg, 0)) para xG acumulado;
una subconsulta escalar para calcular el promedio global de xG;
un JOIN con dbo.Partidos;
una validación que compruebe que no se repite event_id.
Pregunta analítica
¿En qué partidos se generó un volumen ofensivo y un xG superior al promedio, pero la conversión de goles fue inferior a la expectativa?
*/

WITH resumen_tiros AS (
    SELECT
        event_id,
        COUNT(*)                                                   AS tiros,
        COUNT(CASE WHEN type IN ('goal', 'save') THEN 1 END)       AS tiros_a_puerta,
        SUM(COALESCE(xg, 0))                                       AS xg_acumulado
    FROM dbo.Tiros
    GROUP BY event_id
)
SELECT
    p.event_id,
    p.event_date,
    p.home_team,
    p.away_team,
    p.home_score,
    p.away_score,
    r.tiros,
    r.tiros_a_puerta,
    r.xg_acumulado,
    (p.home_score + p.away_score)                    AS goles_totales,
    (p.home_score + p.away_score) - r.xg_acumulado    AS diferencia_goles_xg
FROM dbo.Partidos AS p
JOIN resumen_tiros AS r
    ON p.event_id = r.event_id
WHERE
    r.tiros_a_puerta >= 1
    AND r.xg_acumulado > (
        
        SELECT AVG(xg_acumulado)
        FROM resumen_tiros
    )
    AND (p.home_score + p.away_score) < r.xg_acumulado
ORDER BY diferencia_goles_xg ASC, p.event_id;

;WITH resumen_tiros AS (
    SELECT
        event_id,
        COUNT(*)                                             AS tiros,
        COUNT(CASE WHEN type IN ('goal', 'save') THEN 1 END) AS tiros_a_puerta,
        SUM(COALESCE(xg, 0))                                 AS xg_acumulado
    FROM dbo.Tiros
    GROUP BY event_id
)
SELECT
    COUNT(*)                   AS filas,
    COUNT(DISTINCT event_id)   AS partidos_distintos
FROM (

    SELECT p.event_id
    FROM dbo.Partidos AS p
    JOIN resumen_tiros AS r
        ON p.event_id = r.event_id
    WHERE
        r.tiros_a_puerta >= 1
        AND r.xg_acumulado > (SELECT AVG(xg_acumulado) FROM resumen_tiros)
        AND (p.home_score + p.away_score) < r.xg_acumulado
) AS resultado;
 
/*
La consulta identifica los partidos en los que hubo una alta producción ofensiva, medida por un xG superior 
al promedio del torneo, pero los goles convertidos fueron menores a los esperados según ese xG. 
Además, se exige que haya existido al menos un tiro a puerta. En otras palabras, son partidos donde los equipos 
generaron buenas oportunidades de gol, pero tuvieron una conversión inferior a lo esperado. 
La diferencia entre goles y xG permite observar qué tan por debajo de la expectativa estuvo la cantidad de goles anotados.
*/