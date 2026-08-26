------------ Etapa 1 – Exploración y control de calidad (10 minutos) ------------
--Ejecutar y entregar: (Son 5 consultas)
--1. Los primeros cinco partidos, ordenados por `event_date` y `event_id`.
SELECT TOP 5 *
FROM Partidos
ORDER BY event_date ASC, event_id ASC

--2. Total de filas,total de  `event_id` y total de `event_id` distintos.
SELECT
	COUNT(*) as 'filas totales',
	COUNT(event_id) 'eventos totales',
	COUNT(DISTINCT event_id) as 'eventos unicos'
FROM Partidos

--3. Selecciones locales distintas.
SELECT DISTINCT home_team
FROM Partidos

--4. Selecciones visitantes distintas.
SELECT DISTINCT away_team
FROM Partidos

--5. Fecha mínima y fecha máxima del conjunto.
SELECT 
	MIN(event_date) AS 'Fecha mínima',
	MAX(event_date) AS 'Fecha máxima'
FROM Partidos