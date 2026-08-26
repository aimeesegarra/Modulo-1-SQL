------------ Etapa 2 – Resumen global del torneo ------------
--                  BY: AIMEE SEGARRA
/*
Generar una sola fila con:

1. partidos;
2. goles locales;
3. goles visitantes;
4. goles totales;
5. promedio de goles por partido;
6. mínimo de goles en un partido;
7. máximo de goles en un partido.

La consulta no debe incluir `GROUP BY`.
*/

SELECT
    COUNT(*) AS 'Partidos',
    SUM(home_score) AS 'Goles locales',
    SUM(away_score) AS 'Goles visitantes',
    SUM(home_score + away_score) AS 'Goles_totales',
    AVG((home_score + away_score) * 1.0) AS 'Promedio goles x partido',
    MIN(home_score + away_score) AS 'Min goles x partido',
    MAX(home_score + away_score) AS 'Max goles x partido'
FROM Partidos