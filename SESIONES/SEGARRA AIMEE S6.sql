/*
CASO 1 – PRODUCCIÓN OFENSIVA EXTRAORDINARIA
El equipo editorial prepara un especial sobre los encuentros más
ofensivos del torneo. Necesita una tabla con una fila por partido
que muestre fecha, equipos, marcador, cantidad total de tiros y xG
acumulado. El informe incluirá únicamente partidos cuyo xG acumulado
sea superior al promedio de xG por partido del torneo y se ordenará
desde la mayor producción ofensiva. El contexto del partido debe
conservarse sin repetir event_id.
Tablas: Partidos y Tiros.
Debe evidenciar: CTE, JOIN, subconsulta escalar y validación.
*/
WITH TirosPorPartido AS (
    SELECT
        event_id,
        COUNT(*)                       AS tiros_totales,
        SUM(COALESCE(xg, 0))           AS xg_total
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
    tp.tiros_totales,
    tp.xg_total
FROM dbo.Partidos AS p
JOIN TirosPorPartido AS tp
    ON p.event_id = tp.event_id
WHERE tp.xg_total > (
    SELECT AVG(xg_total)
    FROM TirosPorPartido
)
ORDER BY tp.xg_total DESC

WITH TirosPorPartido AS (
    SELECT event_id, SUM(COALESCE(xg, 0)) AS xg_total
    FROM dbo.Tiros
    GROUP BY event_id
)
SELECT
    COUNT(*) AS filas_resultado,
    COUNT(DISTINCT p.event_id) AS event_id_distintos
FROM dbo.Partidos AS p
JOIN TirosPorPartido AS tp
    ON p.event_id = tp.event_id
WHERE tp.xg_total > (SELECT AVG(xg_total) FROM TirosPorPartido)

/*
CASO 2 – DOMINIO TERRITORIAL SIN SUFICIENTE PELIGRO
Un analista táctico quiere detectar partidos en los que la diferencia
de posesión entre los equipos fue mayor que la diferencia promedio del
torneo, pero el xG conjunto quedó por debajo del promedio por partido.
La salida debe tener una fila por encuentro e incluir equipos, marcador,
posesión local y visitante, diferencia absoluta de posesión, tiros y xG
acumulado. Solo se analizarán encuentros con estadísticas postpartido y
los resultados se ordenarán desde la mayor diferencia de posesión.
Tablas: Partidos, EstadisticasPartido y Tiros.
Debe evidenciar: CTE, varios JOIN y dos subconsultas escalares.
*/
WITH resumen_Tiros AS (
    SELECT 
        event_id, 
        COUNT(*) AS TotalTiros, 
        SUM(COALESCE(xg, 0)) AS xgAcum
    FROM tiros
    GROUP BY event_id
)
select 
    p.event_id,
    p.event_date,
    p.home_team,
    p.away_team,
    p.home_score,
    p.away_score,
    e.home_ball_possession,
    e.away_ball_possession,
    ABS(e.home_ball_possession -e.away_ball_possession) AS diferencia_posesion,
    rt.TotalTiros,
    rt.xgAcum
from partidos p
join EstadisticasPartido e
on p.event_id = e.event_id
join resumen_tiros rt
on rt.event_id =e.event_id
WHERE 
    ABS(e.home_ball_possession - e.away_ball_possession) >
    (
        SELECT AVG(
            ABS(home_ball_possession - away_ball_possession)
        )
        FROM EstadisticasPartido
        WHERE home_ball_possession IS NOT NULL
          AND away_ball_possession IS NOT NULL
    )
AND rt.xgAcum < (
    SELECT AVG(xgAcum)
    FROM resumen_Tiros
)

ORDER BY diferencia_posesion DESC


/*
CASO 3 – INTENSIDAD DISCIPLINARIA INUSUAL
La organización del torneo solicita una revisión de los encuentros con
mayor carga disciplinaria. Necesita una tabla con una fila por partido
que presente equipos, fase, tarjetas, sustituciones y total de incidentes
relevantes. Deben seleccionarse los partidos cuya cantidad de tarjetas
sea superior al promedio por partido. Durante la construcción se deben
conservar también los partidos sin incidentes para comprobar ausencias,
aunque no formen parte de la selección final.
Tablas: Partidos e Incidentes.
Debe evidenciar: CTE, agregación condicional, LEFT JOIN, subconsulta
escalar y manejo de NULL.
*/
WITH IncidentesPorPartido AS (
    SELECT
        p.event_id,
        p.home_team,
        p.away_team,
        p.round_name AS fase,
        SUM(CASE WHEN i.type = 'card' THEN 1 ELSE 0 END)         AS tarjetas,
        SUM(CASE WHEN i.type = 'substitution' THEN 1 ELSE 0 END) AS sustituciones,
        COUNT(i.sequence)                                        AS incidentes_totales,
        SUM(CASE WHEN i.type IN ('card', 'substitution', 'goal') THEN 1 ELSE 0 END) AS incidentes_relevantes
    FROM dbo.Partidos AS p
    LEFT JOIN dbo.Incidentes AS i          
        ON p.event_id = i.event_id
    GROUP BY p.event_id, p.home_team, p.away_team, p.round_name
)

SELECT
    event_id,
    home_team,
    away_team,
    tarjetas,
    sustituciones,
    incidentes_totales
FROM IncidentesPorPartido
WHERE incidentes_totales = 0
 
WITH IncidentesPorPartido AS (
    SELECT
        p.event_id,
        p.home_team,
        p.away_team,
        p.round_name AS fase,
        SUM(CASE WHEN i.type = 'card' THEN 1 ELSE 0 END)         AS tarjetas,
        SUM(CASE WHEN i.type = 'substitution' THEN 1 ELSE 0 END) AS sustituciones,
        SUM(CASE WHEN i.type IN ('card', 'substitution', 'goal') THEN 1 ELSE 0 END) AS incidentes_relevantes
    FROM dbo.Partidos AS p
    LEFT JOIN dbo.Incidentes AS i
        ON p.event_id = i.event_id
    GROUP BY p.event_id, p.home_team, p.away_team, p.round_name
)
SELECT
    event_id,
    home_team,
    away_team,
    fase,
    tarjetas,
    sustituciones,
    incidentes_relevantes
FROM IncidentesPorPartido
WHERE tarjetas > (
    SELECT AVG(tarjetas * 1.0)
    FROM IncidentesPorPartido
)
ORDER BY tarjetas DESC

 /*
CASO 4 – AMENAZA OFENSIVA POR JUGADOR
El área de scouting necesita identificar jugadores cuya producción
acumulada de xG sea superior al promedio entre todos los futbolistas que
registraron al menos un tiro. El resultado debe presentar una fila por
jugador con nombre, posición, club, cantidad de remates, xG acumulado y
goles observados en Tiros. Los registros sin player_id no participarán
en la comparación y la salida se ordenará por xG acumulado descendente.
También debe comprobarse cuántos jugadores de Tiros no encuentran una
coincidencia en el maestro Jugadores.
Tablas: Jugadores y Tiros.
Debe evidenciar: CTE por jugador, JOIN, subconsulta escalar y control de
cobertura de llaves.
*/
WITH TirosPorJugador AS (
    SELECT
        player_id,
        COUNT(*)                                        AS remates,
        SUM(COALESCE(xg, 0))                             AS xg_acumulado,
        SUM(CASE WHEN type = 'goal' THEN 1 ELSE 0 END)   AS goles_observados
    FROM dbo.Tiros
    WHERE player_id IS NOT NULL
    GROUP BY player_id
)
SELECT
    j.name     AS jugador,
    j.position AS posicion,
    j.club,
    tp.remates,
    tp.xg_acumulado,
    tp.goles_observados
FROM TirosPorJugador AS tp
JOIN dbo.Jugadores AS j
    ON tp.player_id = j.player_id
WHERE tp.xg_acumulado > (
    SELECT AVG(xg_acumulado)
    FROM TirosPorJugador
)
ORDER BY tp.xg_acumulado DESC;
 
WITH TirosPorJugador AS (
    SELECT player_id
    FROM dbo.Tiros
    WHERE player_id IS NOT NULL
    GROUP BY player_id
)
SELECT
    COUNT(*) AS jugadores_de_tiros_sin_coincidencia
FROM TirosPorJugador AS tp
LEFT JOIN dbo.Jugadores AS j
    ON tp.player_id = j.player_id
WHERE j.player_id IS NULL