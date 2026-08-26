/*
CASO 1 – EVOLUCIÓN DEL BALANCE DE GOLES (Realizado)

El cuerpo técnico necesita un informe que permita seguir la trayectoria de
cada selección durante la fase de grupos. La tabla original almacena al
equipo en columnas diferentes según haya jugado como local o visitante, lo
que dificulta leer todos sus partidos como una sola historia. El objetivo es
transformar esos dos lados en una estructura común y ordenar cronológicamente
los encuentros de cada selección.

El informe debe mostrar qué ocurrió en cada partido y, al mismo tiempo, cómo
ese resultado modificó el balance total de goles en el campeonato. Por eso se
deben distinguir tres conceptos: la diferencia del partido actual, la
diferencia acumulada hasta ese encuentro y la diferencia obtenida en el
partido inmediatamente anterior. Estas métricas no son equivalentes.

Construya una fila por selección y partido con:
seleccion, event_id, fecha, rival, GF, GC, diferencia_partido,
diferencia_acumulada, numero_partido y diferencia_partido_anterior.

Use dbo.Partidos, UNION ALL, SUM() OVER, ROW_NUMBER() y LAG(). La salida debe
permitir responder cómo comenzó cada selección, cómo evolucionó su balance y
qué resultado aportó cada encuentro al acumulado.

Valide la llave seleccion + event_id. Para Argelia se espera:
- diferencia_partido: -3, +1, 0
- diferencia_acumulada: -3, -2, -2
- diferencia_partido_anterior: NULL, -3, +1
*/

WITH resultados_partidos AS (select 
	event_date fecha_partido,
	event_id,
	home_team seleccion,
	away_team rival,
	home_score GF,
	away_score GC
from partidos 
where group_name is not null

UNION ALL
SELECT 
	event_date fecha_partido,
	event_id,
	away_team,
	home_team,
	away_score,
	home_score
from partidos
), 
partidos_debut AS (
	SELECT *, 
	GF-GC AS DG, 
		RANK() OVER (
		PARTITION BY SELECCION
		ORDER BY GF-GC ASC) as Ranking,
	
		DENSE_RANK() OVER (
		PARTITION BY SELECCION
		ORDER BY GF-GC ASC) DenseRanking,

		ROW_NUMBER() OVER(
		PARTITION BY seleccion
		ORDER BY fecha_partido asc)
		as RowNumber,

		SUM(GF-GC) OVER(
			PARTITION BY SELECCION
			ORDER BY FECHA_PARTIDO, EVENT_ID) DifGolesAcum,
		
		SUM(GF) OVER(
			PARTITION BY SELECCION
			ORDER BY FECHA_PARTIDO, EVENT_ID) GolesAFavorTotales,
		SUM(GC) OVER(
			PARTITION BY SELECCION
			ORDER BY FECHA_PARTIDO, EVENT_ID) GolesEnContraTotales,
		LAG( GF-GC) OVER (
			PARTITION BY SELECCION
			ORDER BY FECHA_PARTIDO, EVENT_ID
			) DIFGOLESPARTIDOANTERIOR
	from resultados_partidos
)
SELECT *
FROM partidos_debut;

/*
CASO 2 – POSICIÓN OFENSIVA DENTRO DE CADA GRUPO (Realizado)

La coordinación deportiva quiere identificar qué selecciones generaron la
mayor producción ofensiva dentro de su propio grupo. No sería adecuado
comparar directamente a todas las selecciones del torneo, porque durante la
fase de grupos cada equipo compite principalmente contra los rivales de su
grupo. Por eso, el ranking debe comenzar nuevamente al cambiar de grupo.

Los datos ofensivos están divididos entre las columnas del equipo local y las
del visitante. Primero deberá relacionar cada partido con sus estadísticas y
normalizar ambos lados para obtener una fila por selección y partido. Después
deberá resumir los goles, tiros, tiros a puerta y xG de todos los encuentros
de la fase de grupos.

Construya una fila por selección y grupo con group_name, seleccion, goles,
tiros, tiros_puerta, xg_acumulado y posicion_xg. La posición debe reflejar el
xG total generado por la selección dentro de su grupo.

Use dbo.Partidos, dbo.EstadisticasPartido, JOIN, UNION ALL, GROUP BY y RANK().
Si dos selecciones tienen el mismo xG acumulado, deben compartir posición y la
siguiente posición debe conservar el salto correspondiente. Valide que exista
una sola fila por combinación group_name + seleccion.
*/
SELECT 
	home_total_shots,
	home_shots_on_target,
	home_expected_goals,
	away_total_shots,
	away_shots_on_target,
	away_expected_goals
FROM dbo.EstadisticasPartido;

SELECT 
	group_name, 
	home_team, 
	home_score, 
	away_team, 
	away_score,
	event_id
FROM partidos;

WITH rendimiento AS(
	SELECT 
		group_name, 
		home_team AS seleccion, 
		home_score AS goles, 
		home_total_shots AS tiros,
		home_shots_on_target AS tiros_a_puerta,
		home_expected_goals AS goles_esperados
	FROM partidos p
	JOIN EstadisticasPartido ep
		ON p.event_id = ep.event_id
	WHERE p.group_name IS NOT NULL
	UNION ALL
	SELECT 
		group_name,
		away_team, 
		away_score,
		away_total_shots,
		away_shots_on_target,
		away_expected_goals
	FROM partidos p
	JOIN EstadisticasPartido ep
		ON p.event_id = ep.event_id
	WHERE p.group_name IS NOT NULL
),
resumen AS(
	SELECT 
		group_name, 
		seleccion,
		SUM(goles) AS goles,
		SUM(tiros) AS tiros,
		SUM(tiros_a_puerta) AS tiros_a_puerta,
		SUM(goles_esperados) AS xg
	FROM rendimiento
	GROUP BY group_name, seleccion
),
ranking AS(
	SELECT *,
		RANK() OVER(
			PARTITION BY group_name
			ORDER BY xg DESC) AS posicion_xg
	FROM resumen
)
SELECT *
FROM ranking
WHERE posicion_xg = 1
ORDER BY 6 DESC;

/*
CASO 3 – COMPARACIÓN Y RANKING DE TIROS DEL PARTIDO 8388 (FALTANTE)

El equipo de análisis quiere reconstruir la historia ofensiva del partido
8388 entre Inglaterra y Argentina. El objetivo no es obtener solamente un
total de tiros, sino conservar cada ocasión para estudiar cuándo ocurrió,
qué equipo la realizó, cuál fue su xG y qué tan peligrosa fue comparada con
las demás oportunidades del mismo equipo.

Para añadir contexto temporal, cada tiro debe mostrar el xG del tiro anterior
realizado por ese equipo. Esto permitirá observar si una ocasión apareció
después de otra oportunidad de mayor o menor calidad. Además, se necesita una
posición de peligro basada en el xG: el tiro con mayor xG de cada equipo debe
recibir la primera posición. El orden usado para recuperar el tiro anterior
es cronológico, mientras que el ranking se ordena por xG descendente.

Construya una fila por tiro con event_id, equipo, sequence, minuto, tipo, xg,
xg_anterior y posicion_peligro.

Use dbo.Partidos, dbo.Tiros, JOIN, LAG() y RANK(). La consulta debe conservar
los 20 tiros del evento 8388, reiniciar las comparaciones para cada equipo y
validar que event_id + sequence no se repita. El primer tiro de cada equipo
debe mostrar NULL en xg_anterior porque no existe una ocasión previa.
*/
SELECT
	p.event_id,
	CASE WHEN t.home = 1 THEN p.home_team ELSE p.away_team END AS equipo,
	t.sequence,
	t.min AS minuto,
	t.type AS tipo,
	t.xg,

	LAG(t.xg) OVER (
		PARTITION BY CASE WHEN t.home = 1 THEN p.home_team ELSE p.away_team END
		ORDER BY t.sequence
	) AS xg_anterior,

	RANK() OVER (
		PARTITION BY CASE WHEN t.home = 1 THEN p.home_team ELSE p.away_team END
		ORDER BY t.xg DESC
	) AS posicion_peligro

FROM dbo.Partidos AS p
JOIN dbo.Tiros AS t
	ON p.event_id = t.event_id
WHERE p.event_id = 8388
ORDER BY equipo, t.sequence;

SELECT
	COUNT(*) AS filas_totales,
	COUNT(DISTINCT CAST(event_id AS VARCHAR(20)) + '-' + CAST(sequence AS VARCHAR(20))) AS llaves_distintas
FROM dbo.Tiros
WHERE event_id = 8388;