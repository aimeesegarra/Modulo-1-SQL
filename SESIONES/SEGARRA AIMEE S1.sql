--SESION 1 : Primeras consultas sobre partidos del Mundial 2026
--Tabla principal: dbo.Partidos
--Objetivo: Explorar la tabla, reconocer su granularidad y escribir consultas SELECT basicas.

--TAREA 1. Muestra todas las columnas de dbo.Partidos.
select * 
from Partidos

--TAREA 2. Muestra solo 10 filas para revisar una muestra inicial.
select top 10 *
from Partidos

--TAREA 3. Selecciona las columnas clave: -- event_id, event_date, home_team, away_team, home_score, away_score.
select event_id, event_date, home_team, away_team, home_score, away_score
from Partidos

--TAREA 4. Usa alias en espanol: -- equipo_local, equipo_visitante, goles_local, goles_visitante.
select event_id as IdEvento, event_date as Fecha, 
home_team as equipo_local, away_team as equipo_visitante, home_score as goles_local, away_score as goles_visitante
from Partidos

--TAREA 5. Lista los grupos disponibles sin repetir valores.
select distinct group_name
from Partidos

--TAREA 6. Lista las fases disponibles sin repetir valores.
select distinct round_name 
from dbo.partidos

--TAREA 7. Muestra una consulta que permita responder: -- que representa cada fila de dbo.Partidos?
select event_date, home_team, away_team, home_score, away_score, round_name, group_name
from Partidos

--RETO. Qué selección tuvo mejor rendimiento ofensivo
select 
	home_team,
	away_team,
	home_score,
	away_score,
	home_score+away_score as goles_totales
FROM Partidos