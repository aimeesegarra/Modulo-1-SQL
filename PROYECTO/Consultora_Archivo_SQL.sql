/* =============================================================================
   LATAM ANALYTICS  ·  Licitacion de consultoria analitica del Mundial 2026
   Integrantes: Andrade Mateo, Asencio Bruno, Lindao Melanie, Martin Cristina y Segarra Aimee
   Base de datos: MundialDB

   PREGUNTA ANALITICA DE LA CONSULTORA
   ¿Como es posible que Colombia dominara el proceso de juego frente a sus
   rivales y aun asi quedara eliminada?

   SELECCION EVALUADA Y RECOMENDADA : Colombia
   UNIVERSO COMPARADO: Colombia, Spain, Argentina, Portugal, Switzerland
   -----------------------------------------------------------------------------
   GRANULARIDAD EN TRES NIVELES
     Nivel 1  dbo.Partidos              -> una fila por partido        (104)
     Nivel 2  #PartidoSeleccion         -> una fila por seleccion+partido
     Nivel 3  Consulta final (BLOQUE 4) -> UNA FILA POR SELECCION        (5)

   Toda tabla con varias filas por partido (Tiros, Incidentes, XgMinuto,
   Momentum, PosicionesPromedio) se AGREGA a nivel partido ANTES de cualquier
   JOIN, para que no multiplique filas. Ver BLOQUE 2 y las validaciones del
   BLOQUE 6.

   -----------------------------------------------------------------------------
   SUPUESTOS METODOLOGICOS DECLARADOS  (cada uno se justifica con datos en el
   BLOQUE 1; el numero entre parentesis remite a la consulta que lo demuestra)

   S1. MARCADOR OFICIAL = 90 minutos + prorroga.  (1.6)
       dbo.Partidos.home_score/away_score guardan el marcador a los 90'.
       Los goles de la prorroga estan aparte, en extra_time_score_home/away.
       Se usa  home_score + COALESCE(extra_time_score_home, 0).
       Sin esta correccion la FINAL (event_id 8390) se contaria como empate
       0-0 en vez del 1-0 con que Espana vencio a Argentina en la prorroga.

   S2. LA TANDA DE PENALES SE EXCLUYE de tiros, goles y xG.  (1.7)
       dbo.Tiros marca esos remates con sit = 'shootout'. No son juego abierto
       y su xG (~0,79 por penal) distorsiona todo el analisis ofensivo.
       Esta exclusion ya fue declarada por la consultora en el Avance 1.
       La tanda si se conserva como criterio de eliminacion (columna
       eliminado_por_penales), porque explica la salida de Colombia.

   S3. GOLES A FAVOR Y EN CONTRA se leen SIEMPRE del marcador de dbo.Partidos,
       nunca contando dbo.Tiros.type = 'goal'.

   S4. TIRO A PUERTA = dbo.Tiros.type IN ('goal','save').  (1.5)
       'post' y 'block' quedan fuera: el balon no termina dentro del arco.

   S5. COMPARACION JUSTA: las selecciones jugaron distinto numero de partidos
       (Colombia y Portugal 5, Switzerland 6, Spain y Argentina 8). Por eso
       TODO indicador del resultado final es una TASA (por partido, por tiro
       o porcentaje). Nunca se comparan totales acumulados.

   S6. MOMENTUM: dbo.Momentum.momentum_value es positivo a favor del equipo
       local. Cuando la seleccion analizada juega de visitante se invierte el
       signo, para que el indicador siempre represente dominio a su favor.

   S7. FASE ALCANZADA: se ordena Grupos=1 ... Final=6. 'Match for 3rd place'
       recibe el mismo orden que 'Semifinals' porque jugarlo no representa
       avanzar mas dentro del cuadro.
   ============================================================================= */

USE MundialDB;
GO


/* =============================================================================
   BLOQUE 0 -- UNIVERSO COMPARADO
   Se declara una sola vez, en vez de repetir un IN (...) en cada consulta.
   ============================================================================= */

IF OBJECT_ID('tempdb..#Universo') IS NOT NULL DROP TABLE #Universo;

CREATE TABLE #Universo (
    seleccion nvarchar(255) NOT NULL PRIMARY KEY,
    rol       nvarchar(30)  NOT NULL   -- Recomendada / Finalista / Contraste
);

INSERT INTO #Universo (seleccion, rol) VALUES
    (N'Colombia'   , N'Recomendada'),
    (N'Spain'      , N'Finalista'  ),
    (N'Argentina'  , N'Finalista'  ),
    (N'Portugal'   , N'Contraste'  ),
    (N'Switzerland', N'Contraste'  );
GO


/* =============================================================================
   BLOQUE 1 -- LIMPIEZA, PREPARACION Y VALIDACIONES PREVIAS
   Se ejecutan ANTES de relacionar nada. Cada consulta responde una pregunta
   concreta sobre la calidad de los datos y respalda un supuesto.
   ============================================================================= */

/* 1.1  Inventario: filas, partidos cubiertos y granularidad de cada tabla. */
PRINT '1.1  Inventario de tablas y granularidad';
SELECT 'Partidos' AS tabla, COUNT(*) AS filas, COUNT(DISTINCT event_id) AS partidos,
       'una fila por partido' AS granularidad FROM dbo.Partidos
UNION ALL SELECT 'EstadisticasPartido', COUNT(*), COUNT(DISTINCT event_id),
       'una fila por partido'                 FROM dbo.EstadisticasPartido
UNION ALL SELECT 'Tiros', COUNT(*), COUNT(DISTINCT event_id),
       'una fila por remate'                  FROM dbo.Tiros
UNION ALL SELECT 'Incidentes', COUNT(*), COUNT(DISTINCT event_id),
       'una fila por incidente'               FROM dbo.Incidentes
UNION ALL SELECT 'Jugadores', COUNT(*), NULL,
       'una fila por jugador convocado'       FROM dbo.Jugadores
UNION ALL SELECT 'XgMinuto (avanzada)', COUNT(*), COUNT(DISTINCT event_id),
       'una fila por partido y minuto'        FROM dbo.XgMinuto
UNION ALL SELECT 'Momentum (avanzada)', COUNT(*), COUNT(DISTINCT event_id),
       'una fila por partido y minuto'        FROM dbo.Momentum
UNION ALL SELECT 'PosicionesPromedio (avanzada)', COUNT(*), COUNT(DISTINCT event_id),
       'una fila por partido, lado y jugador' FROM dbo.PosicionesPromedio;
GO

/* 1.2  LLAVES. Ninguna tabla trae PK ni FK declaradas: se verifica a mano que
        event_id sea llave real donde el analisis lo asume 1:1. */
PRINT '1.2  Verificacion de llaves candidatas';
SELECT 'Partidos.event_id' AS llave_candidata,
       COUNT(*) AS filas, COUNT(DISTINCT event_id) AS valores_distintos,
       CASE WHEN COUNT(*) = COUNT(DISTINCT event_id)
            THEN 'OK: es llave' ELSE 'ERROR: hay duplicados' END AS veredicto
FROM dbo.Partidos
UNION ALL
SELECT 'EstadisticasPartido.event_id', COUNT(*), COUNT(DISTINCT event_id),
       CASE WHEN COUNT(*) = COUNT(DISTINCT event_id)
            THEN 'OK: es llave' ELSE 'ERROR: hay duplicados' END
FROM dbo.EstadisticasPartido;
GO

/* 1.3  Integridad referencial de hecho: todo event_id de las tablas de detalle
        debe existir en Partidos, y ningun partido debe quedarse sin cobertura. */
PRINT '1.3  Cobertura e integridad referencial';
SELECT 'Tiros sin partido' AS control, COUNT(*) AS casos
FROM dbo.Tiros t LEFT JOIN dbo.Partidos p ON p.event_id = t.event_id WHERE p.event_id IS NULL
UNION ALL SELECT 'Incidentes sin partido', COUNT(*)
FROM dbo.Incidentes i LEFT JOIN dbo.Partidos p ON p.event_id = i.event_id WHERE p.event_id IS NULL
UNION ALL SELECT 'XgMinuto sin partido', COUNT(*)
FROM dbo.XgMinuto x LEFT JOIN dbo.Partidos p ON p.event_id = x.event_id WHERE p.event_id IS NULL
UNION ALL SELECT 'Momentum sin partido', COUNT(*)
FROM dbo.Momentum m LEFT JOIN dbo.Partidos p ON p.event_id = m.event_id WHERE p.event_id IS NULL
UNION ALL SELECT 'Partidos sin estadisticas', COUNT(*)
FROM dbo.Partidos p LEFT JOIN dbo.EstadisticasPartido e ON e.event_id = p.event_id WHERE e.event_id IS NULL
UNION ALL SELECT 'Partidos sin XgMinuto', COUNT(*)
FROM dbo.Partidos p LEFT JOIN (SELECT DISTINCT event_id FROM dbo.XgMinuto) x ON x.event_id = p.event_id WHERE x.event_id IS NULL
UNION ALL SELECT 'Partidos sin Momentum', COUNT(*)
FROM dbo.Partidos p LEFT JOIN (SELECT DISTINCT event_id FROM dbo.Momentum) m ON m.event_id = p.event_id WHERE m.event_id IS NULL;
GO

/* 1.4  NULOS en columnas criticas. Tiros.xg nulo se neutraliza con
        COALESCE(xg, 0): se conserva la fila porque el remate existio, pero no
        aporta xG. Queda declarado como limitacion. */
PRINT '1.4  Valores nulos en columnas criticas';
SELECT 'Tiros.xg NULL' AS control, COUNT(*) AS casos,
       CAST(100.0 * COUNT(*) / (SELECT COUNT(*) FROM dbo.Tiros) AS decimal(5,2)) AS pct_tabla
FROM dbo.Tiros WHERE xg IS NULL
UNION ALL SELECT 'Tiros.type NULL', COUNT(*),
       CAST(100.0*COUNT(*)/(SELECT COUNT(*) FROM dbo.Tiros) AS decimal(5,2)) FROM dbo.Tiros WHERE type IS NULL
UNION ALL SELECT 'Tiros.home NULL', COUNT(*),
       CAST(100.0*COUNT(*)/(SELECT COUNT(*) FROM dbo.Tiros) AS decimal(5,2)) FROM dbo.Tiros WHERE home IS NULL
UNION ALL SELECT 'Incidentes.is_home NULL', COUNT(*),
       CAST(100.0*COUNT(*)/(SELECT COUNT(*) FROM dbo.Incidentes) AS decimal(5,2)) FROM dbo.Incidentes WHERE is_home IS NULL;
GO

/* 1.5  DOMINIOS de las categorias que se usan para clasificar.
        Respalda S4 (tiro a puerta) y S2 (tanda de penales). */
PRINT '1.5  Dominio de las columnas categoricas';
SELECT 'Tiros.type' AS columna, type AS valor, COUNT(*) AS filas FROM dbo.Tiros GROUP BY type
UNION ALL SELECT 'Tiros.sit', sit, COUNT(*) FROM dbo.Tiros GROUP BY sit
UNION ALL SELECT 'Incidentes.type', type, COUNT(*) FROM dbo.Incidentes GROUP BY type
ORDER BY columna, filas DESC;
GO

/* 1.6  EVIDENCIA DE S1 -- el marcador de Partidos es el de los 90 minutos.
        Los partidos que pasaron de los 90': se ve que home_score/away_score NO
        incluye los goles de la prorroga, y que la suma con extra_time_score si
        coincide con los goles registrados de forma independiente en Tiros. */
PRINT '1.6  Evidencia del supuesto S1 (prorroga)';
SELECT p.event_id, p.round_name, p.home_team, p.away_team,
       p.home_score AS gol_local_90,  p.away_score AS gol_visita_90,
       p.extra_time_score_home AS gol_local_prorroga,
       p.extra_time_score_away AS gol_visita_prorroga,
       p.home_score + COALESCE(p.extra_time_score_home, 0) AS marcador_final_local,
       p.away_score + COALESCE(p.extra_time_score_away, 0) AS marcador_final_visita,
       p.penalty_shootout_home AS penales_local,
       p.penalty_shootout_away AS penales_visita,
       (SELECT COUNT(*) FROM dbo.Tiros t
         WHERE t.event_id = p.event_id AND t.home = 1
           AND t.type = 'goal' AND t.sit <> 'shootout') AS goles_tiros_local,
       (SELECT COUNT(*) FROM dbo.Tiros t
         WHERE t.event_id = p.event_id AND t.home = 0
           AND t.type = 'goal' AND t.sit <> 'shootout') AS goles_tiros_visita
FROM dbo.Partidos p
WHERE p.extra_time_score_home IS NOT NULL
   OR p.penalty_shootout_home IS NOT NULL
   OR EXISTS (SELECT 1 FROM dbo.Tiros t WHERE t.event_id = p.event_id AND t.sit = 'shootout')
ORDER BY p.event_id;
GO

/* 1.7  EVIDENCIA DE S2 -- cuanto pesa la tanda de penales.
        Del universo comparado solo Colombia y Switzerland disputaron tanda, y
        el efecto sobre su xG y sus goles es de primer orden. */
PRINT '1.7  Evidencia del supuesto S2 (tanda de penales)';
WITH TirosLado AS (
    SELECT CASE WHEN t.home = 1 THEN p.home_team ELSE p.away_team END AS seleccion,
           t.sit, t.type, t.xg
    FROM dbo.Tiros t
    JOIN dbo.Partidos p ON p.event_id = t.event_id
)
SELECT tl.seleccion,
       COUNT(*)                                                     AS tiros_con_tanda,
       SUM(CASE WHEN tl.sit <> 'shootout' THEN 1 ELSE 0 END)        AS tiros_sin_tanda,
       CAST(SUM(COALESCE(tl.xg,0)) AS decimal(10,2))                AS xg_con_tanda,
       CAST(SUM(CASE WHEN tl.sit <> 'shootout' THEN COALESCE(tl.xg,0) ELSE 0 END)
            AS decimal(10,2))                                       AS xg_sin_tanda,
       SUM(CASE WHEN tl.type = 'goal' THEN 1 ELSE 0 END)            AS goles_con_tanda,
       SUM(CASE WHEN tl.type = 'goal' AND tl.sit <> 'shootout'
                THEN 1 ELSE 0 END)                                  AS goles_sin_tanda
FROM TirosLado tl
JOIN #Universo u ON u.seleccion = tl.seleccion
GROUP BY tl.seleccion
ORDER BY tl.seleccion;
GO

/* 1.8  La tabla Jugadores trae DOS columnas de id. La que cruza con Tiros es
        player_id, no id. Se comprueba antes de usarla en la Dimension 5. */
PRINT '1.8  Cual columna de Jugadores cruza con Tiros';
SELECT 'Cruce por player_id' AS metodo,
       COUNT(DISTINCT t.player_id) AS jugadores_que_rematan,
       COUNT(DISTINCT j.player_id) AS encontrados_en_Jugadores
FROM dbo.Tiros t LEFT JOIN dbo.Jugadores j ON j.player_id = t.player_id
UNION ALL
SELECT 'Cruce por id', COUNT(DISTINCT t.player_id), COUNT(DISTINCT j.id)
FROM dbo.Tiros t LEFT JOIN dbo.Jugadores j ON j.id = t.player_id;
GO


/* =============================================================================
   BLOQUE 2 -- CAPA POR PARTIDO  (NIVEL 2 de granularidad)
   #PartidoSeleccion : UNA FILA POR (seleccion, event_id).

   Aqui esta el control de duplicaciones. Cada tabla de detalle se agrega
   PRIMERO a nivel partido+lado, y solo despues se une a Partidos. Si se
   unieran en crudo, un partido con 30 tiros y 4 tarjetas produciria 120 filas
   en lugar de 1 (demostracion numerica en 6.4).

   dbo.Partidos guarda un partido por fila, con columnas home_/away_. Se
   normaliza con dos SELECT unidos por UNION ALL --uno leyendo el lado local y
   otro el visitante-- para que cada seleccion vea sus propias columnas.
   ============================================================================= */

IF OBJECT_ID('tempdb..#PartidoSeleccion') IS NOT NULL DROP TABLE #PartidoSeleccion;

WITH
/* --- Tiros agregados por partido y lado, EXCLUYENDO la tanda (S2) --------- */
TirosLado AS (
    SELECT t.event_id,
           t.home                                                     AS es_local,
           COUNT(*)                                                   AS tiros,
           SUM(CASE WHEN t.type IN ('goal','save') THEN 1 ELSE 0 END) AS tiros_puerta,
           SUM(CASE WHEN t.type = 'goal' THEN 1 ELSE 0 END)           AS goles_juego_abierto,
           SUM(COALESCE(t.xg  , 0))                                   AS xg,
           SUM(COALESCE(t.xgot, 0))                                   AS xgot
    FROM dbo.Tiros t
    WHERE ISNULL(t.sit, '') <> 'shootout'
      AND t.home IS NOT NULL
    GROUP BY t.event_id, t.home
),
/* --- Tarjetas por partido y lado (Incidentes: varias filas por partido) --- */
TarjetasLado AS (
    SELECT i.event_id, i.is_home AS es_local, COUNT(*) AS tarjetas
    FROM dbo.Incidentes i
    WHERE i.type = 'card' AND i.is_home IS NOT NULL
    GROUP BY i.event_id, i.is_home
),
/* --- Momentum promedio del partido (AVANZADA, una fila por minuto) -------- */
MomentumPartido AS (
    SELECT m.event_id, AVG(CAST(m.momentum_value AS decimal(18,6))) AS momentum_local
    FROM dbo.Momentum m
    GROUP BY m.event_id
),
/* --- XgMinuto: xG acumulado hasta el minuto 120 (AVANZADA).
       Se corta en 120 para dejar fuera la tanda, igual que en Tiros (S2).
       Funciona como CONTRASTE INDEPENDIENTE del xG calculado desde Tiros. --- */
XgMinutoLado AS (
    SELECT x.event_id,
           MAX(CASE WHEN x.minute <= 120 THEN x.cum_home END) AS xg_acum_local,
           MAX(CASE WHEN x.minute <= 120 THEN x.cum_away END) AS xg_acum_visita
    FROM dbo.XgMinuto x
    GROUP BY x.event_id
),
/* --- Normalizacion: una fila por seleccion y partido ---------------------- */
Normalizado AS (

    /* ---------- LADO LOCAL ---------- */
    SELECT
        p.home_team                                              AS seleccion,
        p.event_id, p.event_date,
        p.away_team                                              AS rival,
        CAST(1 AS bit)                                           AS es_local,
        COALESCE(p.round_name, 'Fase de grupos')                 AS fase,
        CASE p.round_name WHEN 'Final' THEN 6 WHEN 'Semifinals' THEN 5
             WHEN 'Match for 3rd place' THEN 5 WHEN 'Quarterfinals' THEN 4
             WHEN 'Round of 16' THEN 3 WHEN 'Round of 32' THEN 2 ELSE 1 END AS orden_fase,
        CASE WHEN p.group_name IS NOT NULL THEN 'Grupos' ELSE 'Eliminatorias' END AS etapa,
        p.home_score + COALESCE(p.extra_time_score_home, 0)      AS GF,   -- S1
        p.away_score + COALESCE(p.extra_time_score_away, 0)      AS GC,   -- S1
        CASE WHEN p.penalty_shootout_home < p.penalty_shootout_away
             THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END         AS eliminado_por_penales,
        COALESCE(tf.tiros, 0)               AS tiros,
        COALESCE(tf.tiros_puerta, 0)        AS tiros_puerta,
        COALESCE(tf.goles_juego_abierto, 0) AS goles_juego_abierto,
        COALESCE(tf.xg, 0)                  AS xg,
        COALESCE(tf.xgot, 0)                AS xgot,
        COALESCE(tc.tiros, 0)               AS tiros_contra,
        COALESCE(tc.xg, 0)                  AS xg_contra,
        COALESCE(tc.xgot, 0)                AS xgot_contra,
        e.home_ball_possession              AS posesion,
        e.home_pass_accuracy_pct            AS precision_pases,
        e.home_dangerous_attack             AS ataques_peligrosos,
        e.home_final_third_entries          AS entradas_tercio,
        e.home_touches_in_penalty_area      AS toques_area,
        e.home_fouls                        AS faltas,
        e.home_goals_prevented              AS goles_evitados,
        e.home_goalkeeper_saves             AS atajadas,
        COALESCE(tj.tarjetas, 0)            AS tarjetas,
        mp.momentum_local                   AS momentum,        -- S6
        xm.xg_acum_local                    AS xg_xgminuto
    FROM dbo.Partidos p
    JOIN      #Universo               u  ON u.seleccion = p.home_team
    LEFT JOIN dbo.EstadisticasPartido e  ON e.event_id  = p.event_id
    LEFT JOIN TirosLado               tf ON tf.event_id = p.event_id AND tf.es_local = 1
    LEFT JOIN TirosLado               tc ON tc.event_id = p.event_id AND tc.es_local = 0
    LEFT JOIN TarjetasLado            tj ON tj.event_id = p.event_id AND tj.es_local = 1
    LEFT JOIN MomentumPartido         mp ON mp.event_id = p.event_id
    LEFT JOIN XgMinutoLado            xm ON xm.event_id = p.event_id

    UNION ALL

    /* ---------- LADO VISITANTE ---------- */
    SELECT
        p.away_team, p.event_id, p.event_date, p.home_team, CAST(0 AS bit),
        COALESCE(p.round_name, 'Fase de grupos'),
        CASE p.round_name WHEN 'Final' THEN 6 WHEN 'Semifinals' THEN 5
             WHEN 'Match for 3rd place' THEN 5 WHEN 'Quarterfinals' THEN 4
             WHEN 'Round of 16' THEN 3 WHEN 'Round of 32' THEN 2 ELSE 1 END,
        CASE WHEN p.group_name IS NOT NULL THEN 'Grupos' ELSE 'Eliminatorias' END,
        p.away_score + COALESCE(p.extra_time_score_away, 0),
        p.home_score + COALESCE(p.extra_time_score_home, 0),
        CASE WHEN p.penalty_shootout_away < p.penalty_shootout_home
             THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END,
        COALESCE(tf.tiros, 0), COALESCE(tf.tiros_puerta, 0),
        COALESCE(tf.goles_juego_abierto, 0), COALESCE(tf.xg, 0), COALESCE(tf.xgot, 0),
        COALESCE(tc.tiros, 0), COALESCE(tc.xg, 0), COALESCE(tc.xgot, 0),
        e.away_ball_possession, e.away_pass_accuracy_pct, e.away_dangerous_attack,
        e.away_final_third_entries, e.away_touches_in_penalty_area,
        e.away_fouls, e.away_goals_prevented, e.away_goalkeeper_saves,
        COALESCE(tj.tarjetas, 0),
        -mp.momentum_local,            -- S6: de visitante se invierte el signo
        xm.xg_acum_visita
    FROM dbo.Partidos p
    JOIN      #Universo               u  ON u.seleccion = p.away_team
    LEFT JOIN dbo.EstadisticasPartido e  ON e.event_id  = p.event_id
    LEFT JOIN TirosLado               tf ON tf.event_id = p.event_id AND tf.es_local = 0
    LEFT JOIN TirosLado               tc ON tc.event_id = p.event_id AND tc.es_local = 1
    LEFT JOIN TarjetasLado            tj ON tj.event_id = p.event_id AND tj.es_local = 0
    LEFT JOIN MomentumPartido         mp ON mp.event_id = p.event_id
    LEFT JOIN XgMinutoLado            xm ON xm.event_id = p.event_id
)
SELECT n.*,
       /* El resultado y los puntos se derivan del marcador ya corregido.
          Nota: el criterio 3-1-0 es propio de la fase de grupos; aplicarlo
          tambien a las eliminatorias es una simplificacion declarada que
          permite medir el rendimiento con una sola escala. */
       CASE WHEN n.GF > n.GC THEN 'G' WHEN n.GF = n.GC THEN 'E' ELSE 'P' END AS resultado,
       CASE WHEN n.GF > n.GC THEN 3   WHEN n.GF = n.GC THEN 1   ELSE 0 END   AS puntos
INTO   #PartidoSeleccion
FROM   Normalizado n;
GO

/* 2.1  Control inmediato de la capa intermedia. */
PRINT '2.1  Capa por partido construida';
SELECT COUNT(*) AS filas_nivel2,
       COUNT(DISTINCT seleccion) AS selecciones,
       COUNT(DISTINCT event_id)  AS partidos_distintos
FROM #PartidoSeleccion;
GO

/* 2.2  La capa intermedia, partido a partido. Es la trazabilidad de todo lo
        que viene despues: cualquier cifra del resultado final se puede abrir
        hasta aqui. */
PRINT '2.2  Detalle partido a partido de las cinco selecciones';
SELECT seleccion, event_date AS fecha, rival,
       CASE WHEN es_local = 1 THEN 'Local' ELSE 'Visitante' END AS condicion,
       fase, GF, GC, resultado, puntos, eliminado_por_penales,
       tiros, tiros_puerta,
       CAST(xg        AS decimal(6,3)) AS xg,
       CAST(xg_contra AS decimal(6,3)) AS xg_contra,
       posesion, tarjetas,
       CAST(momentum  AS decimal(6,2)) AS momentum
FROM #PartidoSeleccion
ORDER BY seleccion, event_date;
GO


/* =============================================================================
   BLOQUE 3 -- LINEA BASE DEL TORNEO Y DIMENSIONES DE ANALISIS

   3.0 construye la referencia contra la que se comparan las cinco selecciones:
   las 48 selecciones del Mundial, con exactamente los mismos supuestos. Sin
   esta linea base un hallazgo solo puede decir "Colombia tiro mas que Espana";
   con ella puede decir "Colombia tiro mas que el promedio del torneo", que es
   lo que pide el encargo.
   ============================================================================= */

IF OBJECT_ID('tempdb..#TorneoBase') IS NOT NULL DROP TABLE #TorneoBase;

WITH
TirosLado AS (
    SELECT t.event_id, t.home AS es_local,
           COUNT(*) AS tiros,
           SUM(CASE WHEN t.type IN ('goal','save') THEN 1 ELSE 0 END) AS tiros_puerta,
           SUM(COALESCE(t.xg, 0)) AS xg
    FROM dbo.Tiros t
    WHERE ISNULL(t.sit, '') <> 'shootout' AND t.home IS NOT NULL
    GROUP BY t.event_id, t.home
),
TodoElTorneo AS (
    SELECT p.home_team AS seleccion, p.event_id,
           p.home_score + COALESCE(p.extra_time_score_home, 0) AS GF,
           p.away_score + COALESCE(p.extra_time_score_away, 0) AS GC,
           COALESCE(tf.tiros,0) AS tiros, COALESCE(tf.tiros_puerta,0) AS tiros_puerta,
           COALESCE(tf.xg,0) AS xg, COALESCE(tc.xg,0) AS xg_contra,
           e.home_ball_possession AS posesion
    FROM dbo.Partidos p
    LEFT JOIN dbo.EstadisticasPartido e ON e.event_id = p.event_id
    LEFT JOIN TirosLado tf ON tf.event_id = p.event_id AND tf.es_local = 1
    LEFT JOIN TirosLado tc ON tc.event_id = p.event_id AND tc.es_local = 0
    UNION ALL
    SELECT p.away_team, p.event_id,
           p.away_score + COALESCE(p.extra_time_score_away, 0),
           p.home_score + COALESCE(p.extra_time_score_home, 0),
           COALESCE(tf.tiros,0), COALESCE(tf.tiros_puerta,0),
           COALESCE(tf.xg,0), COALESCE(tc.xg,0),
           e.away_ball_possession
    FROM dbo.Partidos p
    LEFT JOIN dbo.EstadisticasPartido e ON e.event_id = p.event_id
    LEFT JOIN TirosLado tf ON tf.event_id = p.event_id AND tf.es_local = 0
    LEFT JOIN TirosLado tc ON tc.event_id = p.event_id AND tc.es_local = 1
)
SELECT * INTO #TorneoBase FROM TodoElTorneo;
GO

/* 3.0.1  Promedios del torneo: una sola fila, reutilizada como subconsulta
          escalar en las dimensiones y en la consulta final. */
IF OBJECT_ID('tempdb..#TorneoPromedio') IS NOT NULL DROP TABLE #TorneoPromedio;

SELECT
    COUNT(*)                                              AS participaciones,
    COUNT(DISTINCT seleccion)                             AS selecciones,
    CAST(AVG(1.0 * tiros)        AS decimal(10,4))        AS tiros_pp,
    CAST(AVG(1.0 * tiros_puerta) AS decimal(10,4))        AS tiros_puerta_pp,
    CAST(AVG(xg)                 AS decimal(10,4))        AS xg_pp,
    CAST(SUM(xg) / NULLIF(SUM(tiros), 0) AS decimal(10,4))AS xg_por_tiro,
    CAST(AVG(1.0 * GF)           AS decimal(10,4))        AS gf_pp,
    CAST(AVG(1.0 * GC)           AS decimal(10,4))        AS gc_pp,
    CAST(AVG(1.0 * posesion)     AS decimal(10,4))        AS posesion
INTO #TorneoPromedio
FROM #TorneoBase;
GO

PRINT '3.0  Linea base del torneo (48 selecciones, mismos supuestos)';
SELECT * FROM #TorneoPromedio;
GO


/* =============================================================================
   DIMENSION 1 -- RESULTADO COMPETITIVO
   Que consiguio cada seleccion en el marcador.
   Metricas exigidas: PJ, G, E, P, puntos, puntos por partido, GF, GC,
   diferencia de goles y fase alcanzada.
   Recurso SQL: funcion de ventana ROW_NUMBER() para quedarse con la fase mas
   profunda de cada seleccion, y RANK() para ordenar por rendimiento.
   ============================================================================= */
PRINT 'DIMENSION 1 -- Resultado competitivo';

WITH FaseMasProfunda AS (
    SELECT seleccion, fase, eliminado_por_penales,
           ROW_NUMBER() OVER (PARTITION BY seleccion ORDER BY orden_fase DESC) AS rn
    FROM #PartidoSeleccion
),
Resumen AS (
    SELECT seleccion,
           COUNT(*)                                            AS PJ,
           SUM(CASE WHEN resultado = 'G' THEN 1 ELSE 0 END)    AS G,
           SUM(CASE WHEN resultado = 'E' THEN 1 ELSE 0 END)    AS E,
           SUM(CASE WHEN resultado = 'P' THEN 1 ELSE 0 END)    AS P,
           SUM(puntos)                                         AS puntos,
           SUM(GF)                                             AS GF,
           SUM(GC)                                             AS GC
    FROM #PartidoSeleccion
    GROUP BY seleccion
)
SELECT
    r.seleccion                                              AS seleccion,
    r.PJ                                                     AS PJ,
    r.G, r.E, r.P,
    r.puntos                                                 AS puntos,
    CAST(1.0 * r.puntos / r.PJ AS decimal(5,2))              AS puntos_por_partido,
    r.GF                                                     AS goles_favor,
    r.GC                                                     AS goles_contra,
    r.GF - r.GC                                              AS dif_goles,
    CAST(1.0 * (r.GF - r.GC) / r.PJ AS decimal(5,2))         AS dif_goles_por_partido,
    f.fase                                                   AS fase_alcanzada,
    CASE WHEN f.eliminado_por_penales = 1 THEN 'Si' ELSE 'No' END AS salio_por_penales,
    RANK() OVER (ORDER BY 1.0 * r.puntos / r.PJ DESC)        AS rank_puntos_por_partido
FROM Resumen r
JOIN FaseMasProfunda f ON f.seleccion = r.seleccion AND f.rn = 1
ORDER BY puntos_por_partido DESC;
GO


/* =============================================================================
   DIMENSION 2 -- PRODUCCION OFENSIVA
   Cuanto y con que calidad genero cada seleccion.
   Metricas exigidas: tiros por partido, tiros a puerta por partido, xG por
   partido, xG por tiro, goles por tiro y diferencia entre goles reales y xG.
   Recurso SQL: subconsulta escalar contra la linea base del torneo (#3.0).
   Nota: todo excluye la tanda de penales (S2).
   ============================================================================= */
PRINT 'DIMENSION 2 -- Produccion ofensiva';

SELECT
    ps.seleccion,
    COUNT(*)                                                        AS PJ,
    CAST(1.0 * SUM(ps.tiros)        / COUNT(*) AS decimal(6,2))     AS tiros_por_partido,
    CAST(1.0 * SUM(ps.tiros_puerta) / COUNT(*) AS decimal(6,2))     AS tiros_puerta_por_partido,
    CAST(SUM(ps.xg) / COUNT(*)                 AS decimal(6,3))     AS xg_por_partido,
    CAST(SUM(ps.xg) / NULLIF(SUM(ps.tiros), 0) AS decimal(6,4))     AS xg_por_tiro,
    CAST(100.0 * SUM(ps.GF) / NULLIF(SUM(ps.tiros), 0) AS decimal(6,2)) AS goles_por_tiro_pct,
    CAST(SUM(ps.GF) - SUM(ps.xg)               AS decimal(6,2))     AS dif_goles_menos_xg,
    /* comparacion contra el promedio del torneo (subconsulta escalar) */
    CAST(SUM(ps.xg) / COUNT(*) - (SELECT xg_pp FROM #TorneoPromedio) AS decimal(6,3))
                                                                    AS xg_pp_vs_torneo,
    CASE WHEN SUM(ps.xg) / COUNT(*) > (SELECT xg_pp FROM #TorneoPromedio)
         THEN 'Sobre el promedio del torneo' ELSE 'Bajo el promedio del torneo'
    END                                                             AS lectura_xg,
    RANK() OVER (ORDER BY SUM(ps.xg) / COUNT(*) DESC)               AS rank_xg_por_partido
FROM #PartidoSeleccion ps
GROUP BY ps.seleccion
ORDER BY xg_por_partido DESC;
GO


/* =============================================================================
   DIMENSION 3 -- CONTROL Y DOMINIO DEL JUEGO
   Si la seleccion mandaba en el partido.
   Metricas exigidas: posesion, precision de pases, ataques peligrosos,
   entradas al ultimo tercio y UNA METRICA ADICIONAL de control o momentum.
   Metrica adicional: momentum promedio, de la TABLA AVANZADA dbo.Momentum,
   con el signo ya ajustado por lado (S6). Se agrega tambien toques en el area
   rival como indicador de control territorial cerca del arco.
   ============================================================================= */
PRINT 'DIMENSION 3 -- Control y dominio del juego';

SELECT
    ps.seleccion,
    COUNT(*)                                                     AS PJ,
    CAST(AVG(1.0 * ps.posesion)           AS decimal(6,2))       AS posesion_pct,
    CAST(AVG(1.0 * ps.precision_pases)    AS decimal(6,2))       AS precision_pases_pct,
    CAST(AVG(1.0 * ps.ataques_peligrosos) AS decimal(6,2))       AS ataques_peligrosos_pp,
    CAST(AVG(1.0 * ps.entradas_tercio)    AS decimal(6,2))       AS entradas_ultimo_tercio_pp,
    CAST(AVG(1.0 * ps.toques_area)        AS decimal(6,2))       AS toques_area_rival_pp,
    CAST(AVG(ps.momentum)                 AS decimal(6,2))       AS momentum_promedio,
    RANK() OVER (ORDER BY AVG(1.0 * ps.posesion) DESC)           AS rank_posesion,
    RANK() OVER (ORDER BY AVG(ps.momentum) DESC)                 AS rank_momentum
FROM #PartidoSeleccion ps
GROUP BY ps.seleccion
ORDER BY posesion_pct DESC;
GO


/* =============================================================================
   DIMENSION 4 -- SOLIDEZ Y CONSISTENCIA
   Si el rendimiento se sostuvo o dependio de un partido.
   Metricas exigidas: goles recibidos por partido, faltas por partido, tarjetas
   por partido, variacion del xG entre partidos y comparacion entre fase de
   grupos y fases posteriores.
   La variacion se mide con el COEFICIENTE DE VARIACION (desviacion estandar /
   media): es adimensional, asi que una seleccion con mucho xG no aparece
   automaticamente como mas irregular que una de poco xG.
   ============================================================================= */
PRINT 'DIMENSION 4 -- Solidez y consistencia';

WITH PorEtapa AS (
    SELECT seleccion,
           AVG(CASE WHEN etapa = 'Grupos'        THEN xg END) AS xg_pp_grupos,
           AVG(CASE WHEN etapa = 'Eliminatorias' THEN xg END) AS xg_pp_elim,
           AVG(CASE WHEN etapa = 'Grupos'        THEN 1.0*GC END) AS gc_pp_grupos,
           AVG(CASE WHEN etapa = 'Eliminatorias' THEN 1.0*GC END) AS gc_pp_elim
    FROM #PartidoSeleccion
    GROUP BY seleccion
)
SELECT
    ps.seleccion,
    COUNT(*)                                                    AS PJ,
    CAST(1.0 * SUM(ps.GC)       / COUNT(*) AS decimal(6,2))     AS goles_recibidos_pp,
    CAST(1.0 * SUM(ps.faltas)   / COUNT(*) AS decimal(6,2))     AS faltas_pp,
    CAST(1.0 * SUM(ps.tarjetas) / COUNT(*) AS decimal(6,2))     AS tarjetas_pp,
    CAST(STDEV(ps.xg)                      AS decimal(6,3))     AS desv_estandar_xg,
    CAST(STDEV(ps.xg) / NULLIF(AVG(ps.xg), 0) AS decimal(6,3))  AS coef_variacion_xg,
    CAST(pe.xg_pp_grupos AS decimal(6,3))                       AS xg_pp_grupos,
    CAST(pe.xg_pp_elim   AS decimal(6,3))                       AS xg_pp_eliminatorias,
    CAST(pe.xg_pp_elim - pe.xg_pp_grupos AS decimal(6,3))       AS cambio_xg_grupos_a_elim,
    CAST(pe.gc_pp_grupos AS decimal(6,2))                       AS gc_pp_grupos,
    CAST(pe.gc_pp_elim   AS decimal(6,2))                       AS gc_pp_eliminatorias,
    RANK() OVER (ORDER BY STDEV(ps.xg) / NULLIF(AVG(ps.xg), 0) ASC) AS rank_consistencia
FROM #PartidoSeleccion ps
JOIN PorEtapa pe ON pe.seleccion = ps.seleccion
GROUP BY ps.seleccion, pe.xg_pp_grupos, pe.xg_pp_elim, pe.gc_pp_grupos, pe.gc_pp_elim
ORDER BY goles_recibidos_pp ASC;
GO


/* =============================================================================
   DIMENSION 5 -- SOLIDEZ DEFENSIVA Y RENDIMIENTO DE PORTERIA
   Dimension propia de la consultora: es la que responde directamente nuestra
   pregunta analitica. Compara el peligro que el rival GENERO (xG en contra)
   con los goles que realmente ENTRARON.
     brecha_defensiva = xG en contra - goles recibidos
       > 0  recibio menos goles de los que su nivel de riesgo anticipaba
       < 0  recibio mas goles de los esperados
   Se contrasta con goals_prevented, metrica independiente del proveedor
   (xGOT en contra menos goles recibidos): si ambas apuntan igual, el argumento
   deja de depender de un solo calculo propio.
   ============================================================================= */
PRINT 'DIMENSION 5 -- Solidez defensiva y porteria';

SELECT
    ps.seleccion,
    COUNT(*)                                                        AS PJ,
    CAST(1.0 * SUM(ps.tiros_contra) / COUNT(*) AS decimal(6,2))     AS tiros_recibidos_pp,
    CAST(SUM(ps.xg_contra) / COUNT(*)          AS decimal(6,3))     AS xg_contra_pp,
    CAST(SUM(ps.xg_contra)                     AS decimal(6,2))     AS xg_contra_total,
    SUM(ps.GC)                                                      AS goles_recibidos,
    CAST(SUM(ps.xg_contra) - SUM(ps.GC)        AS decimal(6,2))     AS brecha_defensiva,
    CAST(SUM(ps.goles_evitados)                AS decimal(6,2))     AS goles_evitados_portero,
    CAST(1.0 * SUM(ps.atajadas) / COUNT(*)     AS decimal(6,2))     AS atajadas_pp,
    CASE WHEN SUM(ps.xg_contra) - SUM(ps.GC) > 0
         THEN 'Recibio menos goles de los esperados'
         ELSE 'Recibio mas goles de los esperados' END              AS lectura_defensiva,
    RANK() OVER (ORDER BY SUM(ps.xg_contra) - SUM(ps.GC) DESC)      AS rank_brecha_defensiva
FROM #PartidoSeleccion ps
GROUP BY ps.seleccion
ORDER BY brecha_defensiva DESC;
GO


/* =============================================================================
   DIMENSION 6 -- CONTRIBUCION DE JUGADORES  (tabla dbo.Jugadores)
   El encargo pide que Jugadores ayude a explicar el rendimiento de la
   seleccion. Se mide si el peligro ofensivo dependio de pocas figuras o
   estuvo repartido, con un indice de concentracion del xG en el top 3.
   Recurso SQL: ROW_NUMBER() OVER (PARTITION BY ...) para rankear jugadores
   dentro de cada seleccion antes de agregar.
   Se une por player_id, la columna que si cruza (validado en 1.8), y con
   LEFT JOIN para no perder convocados que nunca remataron.
   ============================================================================= */
PRINT 'DIMENSION 6 -- Contribucion de jugadores';

IF OBJECT_ID('tempdb..#Jugadores5') IS NOT NULL DROP TABLE #Jugadores5;

WITH MapeoEquipos AS (
    SELECT DISTINCT p.home_team_id AS team_id, p.home_team AS seleccion
    FROM dbo.Partidos p JOIN #Universo u ON u.seleccion = p.home_team
    UNION
    SELECT DISTINCT p.away_team_id, p.away_team
    FROM dbo.Partidos p JOIN #Universo u ON u.seleccion = p.away_team
),
TirosJugador AS (
    SELECT j.player_id, j.name, j.position, me.seleccion,
           COUNT(t.type)                                              AS tiros,
           SUM(CASE WHEN t.type IN ('goal','save') THEN 1 ELSE 0 END)  AS tiros_puerta,
           SUM(CASE WHEN t.type = 'goal' THEN 1 ELSE 0 END)            AS goles,
           SUM(COALESCE(t.xg, 0))                                      AS xg
    FROM dbo.Jugadores j
    JOIN      MapeoEquipos me ON me.team_id = j.team_id
    LEFT JOIN dbo.Tiros    t  ON t.player_id = j.player_id
                             AND ISNULL(t.sit, '') <> 'shootout'   -- S2
    GROUP BY j.player_id, j.name, j.position, me.seleccion
)
SELECT *,
       ROW_NUMBER() OVER (PARTITION BY seleccion ORDER BY xg DESC, goles DESC) AS puesto_xg
INTO   #Jugadores5
FROM   TirosJugador;
GO

SELECT
    seleccion,
    CAST(SUM(xg) AS decimal(8,2))                                          AS xg_total_seleccion,
    CAST(SUM(CASE WHEN puesto_xg <= 3 THEN xg ELSE 0 END) AS decimal(8,2)) AS xg_top3,
    CAST(100.0 * SUM(CASE WHEN puesto_xg <= 3 THEN xg ELSE 0 END)
         / NULLIF(SUM(xg), 0) AS decimal(6,1))                             AS concentracion_top3_pct,
    MAX(CASE WHEN puesto_xg = 1 THEN name END)                             AS maximo_generador,
    CAST(MAX(CASE WHEN puesto_xg = 1 THEN xg END) AS decimal(6,2))         AS xg_maximo_generador,
    CAST(100.0 * MAX(CASE WHEN puesto_xg = 1 THEN xg END)
         / NULLIF(SUM(xg), 0) AS decimal(6,1))                             AS peso_maximo_generador_pct
FROM #Jugadores5
GROUP BY seleccion
ORDER BY concentracion_top3_pct DESC;
GO


/* =============================================================================
   BLOQUE 4 -- CONSULTA FINAL DE LA CONSULTORA   *** ENTREGABLE PRINCIPAL ***

   GRANULARIDAD: UNA FILA POR SELECCION (nivel 3). Cinco filas exactas.
   Reune los indicadores de las seis dimensiones en una sola tabla comparable.
   Es la consulta que alimenta Consultora_Resultado_Final.xlsx.

   Como leer las unidades:
     _pp o _por_partido -> tasa por partido      _pct -> porcentaje
     xg                 -> goles esperados       rank -> 1 = mejor de las cinco
   Todas las magnitudes son tasas y no totales, para que las selecciones con 5
   partidos y las de 8 sean comparables (S5).
   ============================================================================= */
PRINT '=== BLOQUE 4 -- CONSULTA FINAL: UNA FILA POR SELECCION ===';

WITH
/* --- D1 Resultado competitivo -------------------------------------------- */
D1 AS (
    SELECT seleccion,
           COUNT(*)                                         AS PJ,
           SUM(CASE WHEN resultado = 'G' THEN 1 ELSE 0 END) AS G,
           SUM(CASE WHEN resultado = 'E' THEN 1 ELSE 0 END) AS E,
           SUM(CASE WHEN resultado = 'P' THEN 1 ELSE 0 END) AS P,
           SUM(puntos)                                      AS puntos,
           SUM(GF)                                          AS GF,
           SUM(GC)                                          AS GC,
           MAX(CAST(eliminado_por_penales AS int))          AS salio_penales
    FROM #PartidoSeleccion
    GROUP BY seleccion
),
D1Fase AS (
    SELECT seleccion, fase, orden_fase,
           ROW_NUMBER() OVER (PARTITION BY seleccion ORDER BY orden_fase DESC) AS rn
    FROM #PartidoSeleccion
),
/* --- D2 Produccion ofensiva ---------------------------------------------- */
D2 AS (
    SELECT seleccion,
           1.0 * SUM(tiros)        / COUNT(*)          AS tiros_pp,
           1.0 * SUM(tiros_puerta) / COUNT(*)          AS tiros_puerta_pp,
           SUM(xg) / COUNT(*)                          AS xg_pp,
           SUM(xg) / NULLIF(SUM(tiros), 0)             AS xg_por_tiro,
           100.0 * SUM(GF) / NULLIF(SUM(tiros), 0)     AS goles_por_tiro_pct,
           SUM(GF) - SUM(xg)                           AS dif_goles_xg
    FROM #PartidoSeleccion GROUP BY seleccion
),
/* --- D3 Control y dominio ------------------------------------------------ */
D3 AS (
    SELECT seleccion,
           AVG(1.0 * posesion)           AS posesion,
           AVG(1.0 * precision_pases)    AS precision_pases,
           AVG(1.0 * ataques_peligrosos) AS ataques_peligrosos,
           AVG(1.0 * entradas_tercio)    AS entradas_tercio,
           AVG(1.0 * toques_area)        AS toques_area,
           AVG(momentum)                 AS momentum
    FROM #PartidoSeleccion GROUP BY seleccion
),
/* --- D4 Solidez y consistencia ------------------------------------------- */
D4 AS (
    SELECT seleccion,
           1.0 * SUM(GC)       / COUNT(*)              AS gc_pp,
           1.0 * SUM(faltas)   / COUNT(*)              AS faltas_pp,
           1.0 * SUM(tarjetas) / COUNT(*)              AS tarjetas_pp,
           STDEV(xg) / NULLIF(AVG(xg), 0)              AS cv_xg,
           AVG(CASE WHEN etapa = 'Eliminatorias' THEN xg END)
             - AVG(CASE WHEN etapa = 'Grupos' THEN xg END) AS cambio_xg_etapa
    FROM #PartidoSeleccion GROUP BY seleccion
),
/* --- D5 Solidez defensiva y porteria ------------------------------------- */
D5 AS (
    SELECT seleccion,
           SUM(xg_contra) / COUNT(*)                   AS xg_contra_pp,
           SUM(xg_contra) - SUM(GC)                    AS brecha_defensiva,
           SUM(goles_evitados)                         AS goles_evitados,
           1.0 * SUM(tiros_contra) / COUNT(*)          AS tiros_contra_pp
    FROM #PartidoSeleccion GROUP BY seleccion
),
/* --- D6 Contribucion de jugadores ---------------------------------------- */
D6 AS (
    SELECT seleccion,
           100.0 * SUM(CASE WHEN puesto_xg <= 3 THEN xg ELSE 0 END)
                 / NULLIF(SUM(xg), 0)                  AS concentracion_top3,
           MAX(CASE WHEN puesto_xg = 1 THEN name END)  AS maximo_generador
    FROM #Jugadores5 GROUP BY seleccion
),
/* --- Union de las seis dimensiones --------------------------------------- */
Final AS (
    SELECT
        u.seleccion, u.rol,
        d1.PJ, d1.G, d1.E, d1.P, d1.puntos, d1.GF, d1.GC, d1.salio_penales,
        f.fase,
        d2.tiros_pp, d2.tiros_puerta_pp, d2.xg_pp, d2.xg_por_tiro,
        d2.goles_por_tiro_pct, d2.dif_goles_xg,
        d3.posesion, d3.precision_pases, d3.ataques_peligrosos,
        d3.entradas_tercio, d3.toques_area, d3.momentum,
        d4.gc_pp, d4.faltas_pp, d4.tarjetas_pp, d4.cv_xg, d4.cambio_xg_etapa,
        d5.xg_contra_pp, d5.brecha_defensiva, d5.goles_evitados, d5.tiros_contra_pp,
        d6.concentracion_top3, d6.maximo_generador
    FROM #Universo u
    JOIN D1     d1 ON d1.seleccion = u.seleccion
    JOIN D1Fase f  ON f.seleccion  = u.seleccion AND f.rn = 1
    JOIN D2     d2 ON d2.seleccion = u.seleccion
    JOIN D3     d3 ON d3.seleccion = u.seleccion
    JOIN D4     d4 ON d4.seleccion = u.seleccion
    JOIN D5     d5 ON d5.seleccion = u.seleccion
    JOIN D6     d6 ON d6.seleccion = u.seleccion
)
SELECT
    /* ---------- Identificacion ---------- */
    seleccion                                              AS Seleccion,
    rol                                                    AS Rol_en_el_analisis,
    PJ                                                     AS PJ,
    fase                                                   AS Fase_alcanzada,
    CASE WHEN salio_penales = 1 THEN 'Si' ELSE 'No' END    AS Salio_por_penales,

    /* ---------- D1  Resultado competitivo ---------- */
    G, E, P,
    puntos                                                 AS Puntos,
    CAST(1.0 * puntos / PJ        AS decimal(6,2))         AS Puntos_por_partido,
    GF                                                     AS Goles_favor,
    GC                                                     AS Goles_contra,
    GF - GC                                                AS Dif_goles,
    CAST(1.0 * (GF - GC) / PJ     AS decimal(6,2))         AS Dif_goles_por_partido,

    /* ---------- D2  Produccion ofensiva ---------- */
    CAST(tiros_pp                 AS decimal(6,2))         AS Tiros_por_partido,
    CAST(tiros_puerta_pp          AS decimal(6,2))         AS Tiros_a_puerta_por_partido,
    CAST(xg_pp                    AS decimal(6,3))         AS xG_por_partido,
    CAST(xg_por_tiro              AS decimal(6,4))         AS xG_por_tiro,
    CAST(goles_por_tiro_pct       AS decimal(6,2))         AS Goles_por_tiro_pct,
    CAST(dif_goles_xg             AS decimal(6,2))         AS Dif_goles_menos_xG,

    /* ---------- D3  Control y dominio ---------- */
    CAST(posesion                 AS decimal(6,2))         AS Posesion_pct,
    CAST(precision_pases          AS decimal(6,2))         AS Precision_pases_pct,
    CAST(ataques_peligrosos       AS decimal(6,2))         AS Ataques_peligrosos_por_partido,
    CAST(entradas_tercio          AS decimal(6,2))         AS Entradas_ultimo_tercio_por_partido,
    CAST(toques_area              AS decimal(6,2))         AS Toques_area_rival_por_partido,
    CAST(momentum                 AS decimal(6,2))         AS Momentum_promedio,

    /* ---------- D4  Solidez y consistencia ---------- */
    CAST(gc_pp                    AS decimal(6,2))         AS Goles_recibidos_por_partido,
    CAST(faltas_pp                AS decimal(6,2))         AS Faltas_por_partido,
    CAST(tarjetas_pp              AS decimal(6,2))         AS Tarjetas_por_partido,
    CAST(cv_xg                    AS decimal(6,3))         AS Coef_variacion_xG,
    CAST(cambio_xg_etapa          AS decimal(6,3))         AS Cambio_xG_grupos_a_eliminatorias,

    /* ---------- D5  Solidez defensiva y porteria ---------- */
    CAST(tiros_contra_pp          AS decimal(6,2))         AS Tiros_recibidos_por_partido,
    CAST(xg_contra_pp             AS decimal(6,3))         AS xG_en_contra_por_partido,
    CAST(brecha_defensiva         AS decimal(6,2))         AS Brecha_defensiva_xGcontra_menos_GC,
    CAST(goles_evitados           AS decimal(6,2))         AS Goles_evitados_portero,

    /* ---------- D6  Contribucion de jugadores ---------- */
    CAST(concentracion_top3       AS decimal(6,1))         AS Concentracion_top3_pct,
    maximo_generador                                       AS Maximo_generador_xG,

    /* ---------- Rangos por dimension (1 = mejor de las cinco) ----------
       Funciones de ventana sobre el conjunto ya agregado. Permiten comparar
       dimensiones medidas en unidades distintas sin inventar una escala. */
    RANK() OVER (ORDER BY 1.0 * puntos / PJ DESC)          AS Rank_D1_resultado,
    RANK() OVER (ORDER BY xg_pp DESC)                      AS Rank_D2_ofensiva,
    RANK() OVER (ORDER BY posesion DESC)                   AS Rank_D3_control,
    RANK() OVER (ORDER BY gc_pp ASC)                       AS Rank_D4_solidez,
    RANK() OVER (ORDER BY brecha_defensiva DESC)           AS Rank_D5_defensa,

    /* ---------- Lectura sintetica ----------
       Etiqueta descriptiva, derivada de los propios indicadores. No es un
       juicio: resume en una frase la relacion entre proceso y resultado. */
    CASE
        WHEN 1.0*puntos/PJ >= 2.5 AND gc_pp <= 0.5
             THEN 'Referente integral: resultado y solidez'
        WHEN goles_por_tiro_pct >= 13
             THEN 'Eficiencia de finalizacion'
        WHEN tiros_pp >= 15 AND goles_por_tiro_pct < 10
             THEN 'Volumen alto con baja conversion'
        WHEN brecha_defensiva > 1
             THEN 'Sostenida por la solidez defensiva'
        ELSE 'Perfil intermedio'
    END                                                    AS Lectura_integral
FROM Final
ORDER BY Puntos_por_partido DESC;
GO


/* =============================================================================
   4.1 -- SENSIBILIDAD DE LA RECOMENDACION
   El encargo exige que, si se construye una puntuacion combinada, se declaren
   las ponderaciones y se muestre como cambiaria la conclusion con otras.
   Se promedian los rangos de las cinco dimensiones bajo tres ponderaciones:

     A  Equilibrado         : las cinco dimensiones pesan igual (20% c/u)
     B  Enfasis en resultado: D1 pesa 60%, el resto 10% c/u
     C  Enfasis en proceso  : D2 y D3 pesan 30% c/u, D1 10%, D4 y D5 15% c/u

   Un promedio de rangos mas BAJO es mejor. La lectura honesta de esta tabla es
   parte de la evidencia que CUESTIONA nuestra propia recomendacion.
   ============================================================================= */
PRINT '4.1 -- Sensibilidad: como cambia el orden segun las ponderaciones';

WITH Base AS (
    SELECT ps.seleccion,
           COUNT(*)                                  AS PJ,
           1.0 * SUM(ps.puntos) / COUNT(*)           AS puntos_pp,
           SUM(ps.xg) / COUNT(*)                     AS xg_pp,
           AVG(1.0 * ps.posesion)                    AS posesion,
           1.0 * SUM(ps.GC) / COUNT(*)               AS gc_pp,
           SUM(ps.xg_contra) - SUM(ps.GC)            AS brecha
    FROM #PartidoSeleccion ps GROUP BY ps.seleccion
),
Rangos AS (
    SELECT seleccion,
           RANK() OVER (ORDER BY puntos_pp DESC) AS r1,
           RANK() OVER (ORDER BY xg_pp     DESC) AS r2,
           RANK() OVER (ORDER BY posesion  DESC) AS r3,
           RANK() OVER (ORDER BY gc_pp     ASC ) AS r4,
           RANK() OVER (ORDER BY brecha    DESC) AS r5
    FROM Base
)
SELECT seleccion,
       r1 AS Rank_D1, r2 AS Rank_D2, r3 AS Rank_D3, r4 AS Rank_D4, r5 AS Rank_D5,
       CAST((r1+r2+r3+r4+r5) / 5.0                             AS decimal(5,2)) AS Escenario_A_equilibrado,
       CAST(0.60*r1 + 0.10*r2 + 0.10*r3 + 0.10*r4 + 0.10*r5    AS decimal(5,2)) AS Escenario_B_resultado,
       CAST(0.10*r1 + 0.30*r2 + 0.30*r3 + 0.15*r4 + 0.15*r5    AS decimal(5,2)) AS Escenario_C_proceso,
       RANK() OVER (ORDER BY (r1+r2+r3+r4+r5) / 5.0)                            AS Puesto_A,
       RANK() OVER (ORDER BY 0.60*r1 + 0.10*r2 + 0.10*r3 + 0.10*r4 + 0.10*r5)   AS Puesto_B,
       RANK() OVER (ORDER BY 0.10*r1 + 0.30*r2 + 0.30*r3 + 0.15*r4 + 0.15*r5)   AS Puesto_C
FROM Rangos
ORDER BY Escenario_A_equilibrado;
GO


/* =============================================================================
   BLOQUE 5 -- CONSULTA DE DETALLE DE LA SELECCION RECOMENDADA: COLOMBIA
   *** ENTREGABLE EXIGIDO ***
   La tabla final compara; estas consultas explican. Bajan de "una fila por
   seleccion" a "un partido de Colombia por fila" y a "un jugador por fila".
   ============================================================================= */


/* -----------------------------------------------------------------------------
   5.0  ¿DOMINO COLOMBIA EL PROCESO DE JUEGO?  *** PREMISA DE LA PREGUNTA ***
   Compara a Colombia contra SUS PROPIOS RIVALES, partido a partido. La tabla
   final del BLOQUE 4 compara a Colombia con otras selecciones, que es una
   pregunta distinta: aquella dice si domino mas que Espana, esta dice si
   domino a quien tenia enfrente. Solo la segunda puede validar la premisa.
   ----------------------------------------------------------------------------- */
PRINT '5.0  Colombia frente a sus propios rivales';

WITH TirosPuertaLado AS (
    /* se agrega ANTES del JOIN, como todas las tablas de detalle */
    SELECT t.event_id, t.home AS es_local,
           SUM(CASE WHEN t.type IN ('goal','save') THEN 1 ELSE 0 END) AS a_puerta
    FROM dbo.Tiros t
    WHERE ISNULL(t.sit,'') <> 'shootout' AND t.home IS NOT NULL
    GROUP BY t.event_id, t.home
),
Colombia AS (
    SELECT ps.event_id, ps.tiros, ps.tiros_puerta, ps.xg, ps.GF,
           ps.tiros_contra, ps.xg_contra, ps.GC,
           /* tiros a puerta del rival: el lado contrario al de Colombia */
           COALESCE(CASE WHEN ps.es_local = 1 THEN tv.a_puerta ELSE tl.a_puerta END, 0)
                                                            AS tiros_puerta_contra,
           ps.posesion, ps.ataques_peligrosos, ps.entradas_tercio, ps.toques_area,
           /* del rival solo hay columnas en EstadisticasPartido: se leen del
              lado contrario segun donde jugo Colombia */
           CASE WHEN ps.es_local = 1 THEN e.away_ball_possession
                ELSE e.home_ball_possession END          AS posesion_rival,
           CASE WHEN ps.es_local = 1 THEN e.away_dangerous_attack
                ELSE e.home_dangerous_attack END         AS ataques_rival,
           CASE WHEN ps.es_local = 1 THEN e.away_final_third_entries
                ELSE e.home_final_third_entries END      AS entradas_rival,
           CASE WHEN ps.es_local = 1 THEN e.away_touches_in_penalty_area
                ELSE e.home_touches_in_penalty_area END  AS toques_rival
    FROM #PartidoSeleccion ps
    JOIN      dbo.EstadisticasPartido e  ON e.event_id  = ps.event_id
    LEFT JOIN TirosPuertaLado          tl ON tl.event_id = ps.event_id AND tl.es_local = 1
    LEFT JOIN TirosPuertaLado          tv ON tv.event_id = ps.event_id AND tv.es_local = 0
    WHERE ps.seleccion = N'Colombia'
)
SELECT indicador, unidad,
       CAST(colombia AS decimal(8,2)) AS Colombia,
       CAST(rivales  AS decimal(8,2)) AS Sus_rivales,
       CAST(colombia / NULLIF(rivales, 0) AS decimal(6,2)) AS Cuantas_veces_mas,
       CASE WHEN colombia > rivales THEN 'Domina Colombia' ELSE 'Domina el rival' END AS lectura
FROM (
    SELECT 1 orden, 'Tiros por partido' indicador, 'tiros' unidad,
           1.0*SUM(tiros)/COUNT(*) colombia, 1.0*SUM(tiros_contra)/COUNT(*) rivales FROM Colombia
    UNION ALL SELECT 2, 'Tiros a puerta por partido', 'tiros',
           1.0*SUM(tiros_puerta)/COUNT(*), 1.0*SUM(tiros_puerta_contra)/COUNT(*) FROM Colombia
    UNION ALL SELECT 3, 'xG por partido', 'goles esperados',
           SUM(xg)/COUNT(*), SUM(xg_contra)/COUNT(*) FROM Colombia
    UNION ALL SELECT 4, 'Posesion promedio', '%',
           AVG(1.0*posesion), AVG(1.0*posesion_rival) FROM Colombia
    UNION ALL SELECT 5, 'Ataques peligrosos por partido', 'ataques',
           AVG(1.0*ataques_peligrosos), AVG(1.0*ataques_rival) FROM Colombia
    UNION ALL SELECT 6, 'Entradas al ultimo tercio por partido', 'entradas',
           AVG(1.0*entradas_tercio), AVG(1.0*entradas_rival) FROM Colombia
    UNION ALL SELECT 7, 'Toques en el area rival por partido', 'toques',
           AVG(1.0*toques_area), AVG(1.0*toques_rival) FROM Colombia
    UNION ALL SELECT 8, 'Goles marcados en el torneo', 'goles',
           1.0*SUM(GF), 1.0*SUM(GC) FROM Colombia
) z
ORDER BY orden;
GO

/* INTERPRETACION DE 5.0
   La premisa de la pregunta se confirma sin ambiguedad: Colombia supera a sus
   rivales en TODOS los indicadores del proceso de juego, no en alguno suelto.
   Duplica sus tiros, cuadruplica sus tiros a puerta, genera dos veces y media
   su xG, tiene mas posesion, mas ataques peligrosos, mas entradas al ultimo
   tercio y mas del doble de toques dentro del area contraria. Y marco 5 goles
   por 1 recibido. El dominio existio; la pregunta es por que no alcanzo. */


/* -----------------------------------------------------------------------------
   5.1  Colombia partido a partido, con acumulados del torneo.
   Recurso SQL: funciones de ventana con marco acumulado
   SUM(...) OVER (ORDER BY event_date ...), que es lo que permite ver si la
   brecha entre xG y goles se abre o se cierra a lo largo del torneo.
   ----------------------------------------------------------------------------- */
PRINT '5.1  Colombia partido a partido (con acumulados)';

SELECT
    ROW_NUMBER() OVER (ORDER BY event_date, event_id)          AS jornada,
    event_date                                                 AS fecha,
    rival,
    CASE WHEN es_local = 1 THEN 'Local' ELSE 'Visitante' END    AS condicion,
    fase,
    CAST(GF AS varchar(2)) + '-' + CAST(GC AS varchar(2))       AS marcador,
    resultado,
    tiros, tiros_puerta,
    CAST(xg        AS decimal(6,3))                            AS xg_favor,
    CAST(xg_contra AS decimal(6,3))                            AS xg_contra,
    posesion                                                   AS posesion_pct,
    CAST(momentum  AS decimal(6,2))                            AS momentum,
    /* --- acumulados a lo largo del torneo (window functions) --- */
    SUM(GF)  OVER (ORDER BY event_date, event_id
                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)          AS goles_favor_acum,
    CAST(SUM(xg) OVER (ORDER BY event_date, event_id
                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS decimal(6,2)) AS xg_favor_acum,
    SUM(GC)  OVER (ORDER BY event_date, event_id
                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)          AS goles_contra_acum,
    CAST(SUM(xg_contra) OVER (ORDER BY event_date, event_id
                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS decimal(6,2)) AS xg_contra_acum,
    /* brecha defensiva acumulada: el indicador central de nuestra pregunta */
    CAST(SUM(xg_contra - GC) OVER (ORDER BY event_date, event_id
                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS decimal(6,2)) AS brecha_defensiva_acum,
    /* variacion respecto del partido anterior */
    CAST(xg - LAG(xg) OVER (ORDER BY event_date, event_id) AS decimal(6,3))    AS cambio_xg_vs_partido_previo
FROM #PartidoSeleccion
WHERE seleccion = N'Colombia'
ORDER BY event_date, event_id;
GO


/* -----------------------------------------------------------------------------
   5.2  EVALUACION INTEGRAL DE COLOMBIA, dimension por dimension.
   Una fila por dimension, con la evidencia numerica que la sostiene y la
   comparacion contra el promedio del torneo o contra las finalistas.
   ----------------------------------------------------------------------------- */
PRINT '5.2  Evaluacion integral de Colombia por dimension';

WITH C AS (   -- Colombia, ya agregada
    SELECT COUNT(*) PJ, SUM(puntos) puntos, SUM(GF) GF, SUM(GC) GC,
           1.0*SUM(tiros)/COUNT(*) tiros_pp,
           SUM(xg)/COUNT(*) xg_pp,
           SUM(xg)/NULLIF(SUM(tiros),0) xg_tiro,
           100.0*SUM(GF)/NULLIF(SUM(tiros),0) goles_tiro,
           AVG(1.0*posesion) posesion,
           1.0*SUM(GC)/COUNT(*) gc_pp,
           SUM(xg_contra)-SUM(GC) brecha,
           AVG(momentum) momentum,
           STDEV(xg)/NULLIF(AVG(xg),0) cv
    FROM #PartidoSeleccion WHERE seleccion = N'Colombia'
),
T AS (SELECT * FROM #TorneoPromedio)
SELECT dimension, evaluacion, evidencia_principal FROM (
    SELECT 1 AS orden, 'D1 Resultado competitivo' AS dimension,
           'Solido pero corto' AS evaluacion,
           CAST(CAST(1.0*C.puntos/C.PJ AS decimal(4,2)) AS varchar(10))
             + ' puntos por partido, invicta en 5 partidos, eliminada en Octavos por penales' AS evidencia_principal
    FROM C
    UNION ALL
    SELECT 2, 'D2 Produccion ofensiva',
           'Mucho volumen, poca calidad',
           CAST(CAST(C.tiros_pp AS decimal(5,2)) AS varchar(10)) + ' tiros por partido (el mas alto del grupo) pero '
             + CAST(CAST(C.xg_tiro AS decimal(5,4)) AS varchar(10)) + ' xG por tiro (el mas bajo) y solo '
             + CAST(CAST(C.goles_tiro AS decimal(5,2)) AS varchar(10)) + '% de conversion'
    FROM C
    UNION ALL
    SELECT 3, 'D2b Generacion vs torneo',
           'En el promedio, no por encima',
           CAST(CAST(C.xg_pp AS decimal(5,3)) AS varchar(10)) + ' xG por partido frente a '
             + CAST(CAST(T.xg_pp AS decimal(5,3)) AS varchar(10)) + ' del promedio del torneo'
    FROM C CROSS JOIN T
    UNION ALL
    SELECT 4, 'D3 Control y dominio',
           'Bajo control sostenido, momentum alto',
           CAST(CAST(C.posesion AS decimal(5,2)) AS varchar(10)) + '% de posesion (4o de 5) con momentum promedio de '
             + CAST(CAST(C.momentum AS decimal(5,2)) AS varchar(10)) + ' (2o de 5): domino a rafagas, no de forma estructurada'
    FROM C
    UNION ALL
    SELECT 5, 'D4 Solidez y consistencia',
           'Muy solida y muy regular',
           CAST(CAST(C.gc_pp AS decimal(5,2)) AS varchar(10)) + ' goles recibidos por partido y coeficiente de variacion del xG de '
             + CAST(CAST(C.cv AS decimal(5,3)) AS varchar(10)) + ' (el mas bajo del grupo)'
    FROM C
    UNION ALL
    SELECT 6, 'D5 Defensa y porteria',
           'Rindio por encima de lo esperado',
           'Recibio 1 gol cuando el xG de los rivales sumo '
             + CAST(CAST(C.brecha + C.GC AS decimal(5,2)) AS varchar(10)) + ': brecha defensiva de +'
             + CAST(CAST(C.brecha AS decimal(5,2)) AS varchar(10))
    FROM C
    UNION ALL
    SELECT 7, 'D6 Contribucion de jugadores',
           'Peligro repartido, sin dependencia',
           'Los 3 mayores generadores de xG concentran el '
             + CAST((SELECT CAST(100.0*SUM(CASE WHEN puesto_xg<=3 THEN xg ELSE 0 END)/NULLIF(SUM(xg),0) AS decimal(5,1))
                     FROM #Jugadores5 WHERE seleccion = N'Colombia') AS varchar(10))
             + '% del total, la cifra mas baja del grupo comparado'
) z
ORDER BY orden;
GO


/* -----------------------------------------------------------------------------
   5.3  COMPARACION DIRECTA CON ESPANA Y ARGENTINA  *** EXIGIDA POR EL ENCARGO ***
   Como la seleccion recomendada no es ninguna de las dos finalistas, hay que
   decir explicitamente en que dimensiones esta mejor, en cuales peor, y por
   que la recomendacion sigue siendo defendible.
   ----------------------------------------------------------------------------- */
PRINT '5.3  Colombia frente a Espana y Argentina';

WITH M AS (
    SELECT seleccion,
           1.0*SUM(puntos)/COUNT(*)                    AS puntos_pp,
           1.0*SUM(tiros)/COUNT(*)                     AS tiros_pp,
           SUM(xg)/COUNT(*)                            AS xg_pp,
           SUM(xg)/NULLIF(SUM(tiros),0)                AS xg_tiro,
           100.0*SUM(GF)/NULLIF(SUM(tiros),0)          AS goles_tiro,
           AVG(1.0*posesion)                           AS posesion,
           AVG(1.0*precision_pases)                    AS precision_pases,
           AVG(momentum)                               AS momentum,
           1.0*SUM(GC)/COUNT(*)                        AS gc_pp,
           SUM(xg_contra)/COUNT(*)                     AS xg_contra_pp,
           SUM(xg_contra)-SUM(GC)                      AS brecha,
           STDEV(xg)/NULLIF(AVG(xg),0)                 AS cv
    FROM #PartidoSeleccion GROUP BY seleccion
),
P AS (
    SELECT
      MAX(CASE WHEN seleccion=N'Colombia'  THEN puntos_pp END) col_puntos,
      MAX(CASE WHEN seleccion=N'Spain'     THEN puntos_pp END) esp_puntos,
      MAX(CASE WHEN seleccion=N'Argentina' THEN puntos_pp END) arg_puntos,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN tiros_pp END) col_tiros,
      MAX(CASE WHEN seleccion=N'Spain'     THEN tiros_pp END) esp_tiros,
      MAX(CASE WHEN seleccion=N'Argentina' THEN tiros_pp END) arg_tiros,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN xg_pp END) col_xg,
      MAX(CASE WHEN seleccion=N'Spain'     THEN xg_pp END) esp_xg,
      MAX(CASE WHEN seleccion=N'Argentina' THEN xg_pp END) arg_xg,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN xg_tiro END) col_xgt,
      MAX(CASE WHEN seleccion=N'Spain'     THEN xg_tiro END) esp_xgt,
      MAX(CASE WHEN seleccion=N'Argentina' THEN xg_tiro END) arg_xgt,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN goles_tiro END) col_gt,
      MAX(CASE WHEN seleccion=N'Spain'     THEN goles_tiro END) esp_gt,
      MAX(CASE WHEN seleccion=N'Argentina' THEN goles_tiro END) arg_gt,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN posesion END) col_pos,
      MAX(CASE WHEN seleccion=N'Spain'     THEN posesion END) esp_pos,
      MAX(CASE WHEN seleccion=N'Argentina' THEN posesion END) arg_pos,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN momentum END) col_mom,
      MAX(CASE WHEN seleccion=N'Spain'     THEN momentum END) esp_mom,
      MAX(CASE WHEN seleccion=N'Argentina' THEN momentum END) arg_mom,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN gc_pp END) col_gc,
      MAX(CASE WHEN seleccion=N'Spain'     THEN gc_pp END) esp_gc,
      MAX(CASE WHEN seleccion=N'Argentina' THEN gc_pp END) arg_gc,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN brecha END) col_br,
      MAX(CASE WHEN seleccion=N'Spain'     THEN brecha END) esp_br,
      MAX(CASE WHEN seleccion=N'Argentina' THEN brecha END) arg_br,
      MAX(CASE WHEN seleccion=N'Colombia'  THEN cv END) col_cv,
      MAX(CASE WHEN seleccion=N'Spain'     THEN cv END) esp_cv,
      MAX(CASE WHEN seleccion=N'Argentina' THEN cv END) arg_cv
    FROM M
)
SELECT orden, indicador, unidad,
       CAST(colombia  AS decimal(8,3)) AS Colombia,
       CAST(espana    AS decimal(8,3)) AS Espana,
       CAST(argentina AS decimal(8,3)) AS Argentina,
       veredicto
FROM (
    SELECT 1 orden,'Puntos por partido' indicador,'puntos/partido' unidad, col_puntos colombia, esp_puntos espana, arg_puntos argentina,
           CASE WHEN col_puntos >= esp_puntos AND col_puntos >= arg_puntos THEN 'Colombia mejor'
                WHEN col_puntos <  esp_puntos AND col_puntos <  arg_puntos THEN 'Colombia peor'
                ELSE 'Intermedia' END veredicto FROM P
    UNION ALL SELECT 2,'Tiros por partido','tiros/partido', col_tiros, esp_tiros, arg_tiros,
           CASE WHEN col_tiros >= esp_tiros AND col_tiros >= arg_tiros THEN 'Colombia mejor'
                WHEN col_tiros <  esp_tiros AND col_tiros <  arg_tiros THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
    UNION ALL SELECT 3,'xG por partido','goles esperados/partido', col_xg, esp_xg, arg_xg,
           CASE WHEN col_xg >= esp_xg AND col_xg >= arg_xg THEN 'Colombia mejor'
                WHEN col_xg <  esp_xg AND col_xg <  arg_xg THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
    UNION ALL SELECT 4,'xG por tiro (calidad de ocasion)','goles esperados/tiro', col_xgt, esp_xgt, arg_xgt,
           CASE WHEN col_xgt >= esp_xgt AND col_xgt >= arg_xgt THEN 'Colombia mejor'
                WHEN col_xgt <  esp_xgt AND col_xgt <  arg_xgt THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
    UNION ALL SELECT 5,'Conversion (goles por tiro)','%', col_gt, esp_gt, arg_gt,
           CASE WHEN col_gt >= esp_gt AND col_gt >= arg_gt THEN 'Colombia mejor'
                WHEN col_gt <  esp_gt AND col_gt <  arg_gt THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
    UNION ALL SELECT 6,'Posesion promedio','%', col_pos, esp_pos, arg_pos,
           CASE WHEN col_pos >= esp_pos AND col_pos >= arg_pos THEN 'Colombia mejor'
                WHEN col_pos <  esp_pos AND col_pos <  arg_pos THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
    UNION ALL SELECT 7,'Momentum promedio','indice', col_mom, esp_mom, arg_mom,
           CASE WHEN col_mom >= esp_mom AND col_mom >= arg_mom THEN 'Colombia mejor'
                WHEN col_mom <  esp_mom AND col_mom <  arg_mom THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
    UNION ALL SELECT 8,'Goles recibidos por partido','goles/partido', col_gc, esp_gc, arg_gc,
           CASE WHEN col_gc <= esp_gc AND col_gc <= arg_gc THEN 'Colombia mejor'
                WHEN col_gc >  esp_gc AND col_gc >  arg_gc THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
    UNION ALL SELECT 9,'Brecha defensiva (xG contra - goles recibidos)','goles', col_br, esp_br, arg_br,
           CASE WHEN col_br >= esp_br AND col_br >= arg_br THEN 'Colombia mejor'
                WHEN col_br <  esp_br AND col_br <  arg_br THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
    UNION ALL SELECT 10,'Coef. de variacion del xG (menor = mas regular)','indice', col_cv, esp_cv, arg_cv,
           CASE WHEN col_cv <= esp_cv AND col_cv <= arg_cv THEN 'Colombia mejor'
                WHEN col_cv >  esp_cv AND col_cv >  arg_cv THEN 'Colombia peor' ELSE 'Intermedia' END FROM P
) z
ORDER BY orden;
GO


/* -----------------------------------------------------------------------------
   5.4  Quienes generaron el peligro de Colombia (tabla dbo.Jugadores).
   ----------------------------------------------------------------------------- */
PRINT '5.4  Principales generadores de xG de Colombia';

SELECT puesto_xg AS puesto, name AS jugador, position AS posicion,
       tiros, tiros_puerta AS a_puerta,
       CAST(xg AS decimal(6,2)) AS xg,
       goles,
       CAST(goles - xg AS decimal(6,2)) AS dif_goles_menos_xg,
       /* el denominador es el xG de TODO el plantel, no solo el de los 8 mostrados */
       CAST(100.0 * xg / NULLIF((SELECT SUM(xg) FROM #Jugadores5 WHERE seleccion = N'Colombia'), 0)
            AS decimal(5,1)) AS pct_del_xg_del_equipo
FROM #Jugadores5
WHERE seleccion = N'Colombia' AND puesto_xg <= 8
ORDER BY puesto_xg;
GO


/* -----------------------------------------------------------------------------
   5.5  Evolucion del peligro dentro de los partidos de Colombia.
   Usa la TABLA AVANZADA dbo.XgMinuto (una fila por partido y minuto) agregada
   por tramos de 15 minutos. Alimenta el grafico complementario de la
   presentacion y muestra si el peligro se construyo pronto o tarde.
   ----------------------------------------------------------------------------- */
PRINT '5.5  Colombia: xG generado por tramos de 15 minutos';

WITH XgColombia AS (
    SELECT x.event_id, x.minute,
           CASE WHEN p.home_team = N'Colombia' THEN x.xg_home ELSE x.xg_away END AS xg_favor,
           CASE WHEN p.home_team = N'Colombia' THEN x.xg_away ELSE x.xg_home END AS xg_contra
    FROM dbo.XgMinuto x
    JOIN dbo.Partidos p ON p.event_id = x.event_id
    WHERE (p.home_team = N'Colombia' OR p.away_team = N'Colombia')
      AND x.minute <= 90          -- se excluyen prorroga y tanda (S2)
)
SELECT
    CASE WHEN minute <= 15 THEN '00-15' WHEN minute <= 30 THEN '16-30'
         WHEN minute <= 45 THEN '31-45' WHEN minute <= 60 THEN '46-60'
         WHEN minute <= 75 THEN '61-75' ELSE '76-90' END           AS tramo,
    CAST(SUM(COALESCE(xg_favor , 0)) AS decimal(6,3))              AS xg_favor,
    CAST(SUM(COALESCE(xg_contra, 0)) AS decimal(6,3))              AS xg_contra,
    CAST(SUM(COALESCE(xg_favor,0)) - SUM(COALESCE(xg_contra,0)) AS decimal(6,3)) AS xg_neto
FROM XgColombia
GROUP BY CASE WHEN minute <= 15 THEN '00-15' WHEN minute <= 30 THEN '16-30'
              WHEN minute <= 45 THEN '31-45' WHEN minute <= 60 THEN '46-60'
              WHEN minute <= 75 THEN '61-75' ELSE '76-90' END
ORDER BY tramo;
GO


/* =============================================================================
   BLOQUE 6 -- VALIDACIONES DE FILAS, LLAVES, DUPLICACIONES Y GRANULARIDAD
   *** ENTREGABLE EXIGIDO ***
   Las del BLOQUE 1 se hicieron ANTES de relacionar. Estas se hacen DESPUES,
   sobre el resultado ya construido. Cada una debe devolver 'OK'.
   ============================================================================= */


/* 6.1  CONTEO DE FILAS. La capa intermedia debe tener exactamente una fila por
        cada participacion real de las cinco selecciones. */
PRINT '6.1  Conteo de filas de la capa intermedia';

SELECT
    (SELECT COUNT(*) FROM #PartidoSeleccion)                      AS filas_obtenidas,
    (SELECT COUNT(*) FROM dbo.Partidos p JOIN #Universo u
            ON u.seleccion IN (p.home_team, p.away_team))         AS filas_esperadas,
    CASE WHEN (SELECT COUNT(*) FROM #PartidoSeleccion)
            = (SELECT COUNT(*) FROM dbo.Partidos p JOIN #Universo u
                      ON u.seleccion IN (p.home_team, p.away_team))
         THEN 'OK' ELSE 'ERROR' END                               AS veredicto;
GO


/* 6.2  LLAVE DE LA CAPA INTERMEDIA. (seleccion, event_id) debe ser unica: si
        una seleccion apareciera dos veces en el mismo partido, todas las sumas
        estarian dobladas. Debe devolver 0 filas. */
PRINT '6.2  Duplicados de la llave (seleccion, event_id) -- debe salir vacio';

SELECT seleccion, event_id, COUNT(*) AS repeticiones
FROM #PartidoSeleccion
GROUP BY seleccion, event_id
HAVING COUNT(*) > 1;
GO


/* 6.3  PARTIDOS POR SELECCION. Se contrasta el conteo de la capa intermedia
        contra un conteo independiente hecho directamente sobre dbo.Partidos. */
PRINT '6.3  Partidos por seleccion: capa intermedia vs conteo directo';

SELECT ps.seleccion,
       COUNT(*) AS partidos_en_capa_intermedia,
       (SELECT COUNT(*) FROM dbo.Partidos p
         WHERE p.home_team = ps.seleccion OR p.away_team = ps.seleccion) AS partidos_reales,
       CASE WHEN COUNT(*) = (SELECT COUNT(*) FROM dbo.Partidos p
                              WHERE p.home_team = ps.seleccion OR p.away_team = ps.seleccion)
            THEN 'OK' ELSE 'ERROR' END AS veredicto
FROM #PartidoSeleccion ps
GROUP BY ps.seleccion
ORDER BY ps.seleccion;
GO


/* 6.4  DEMOSTRACION DEL RIESGO DE DUPLICACION.
        Esta es la razon de agregar antes de unir. Se compara el conteo real de
        tiros con el que saldria si Tiros e Incidentes se unieran en crudo por
        event_id: el producto cartesiano infla el resultado varias veces. */
PRINT '6.4  Por que se agrega ANTES del JOIN (demostracion numerica)';

SELECT
    (SELECT COUNT(*) FROM dbo.Tiros)                              AS tiros_reales,
    (SELECT COUNT(*) FROM dbo.Incidentes WHERE type = 'card')     AS tarjetas_reales,
    (SELECT COUNT(*) FROM dbo.Tiros t
        JOIN dbo.Incidentes i ON i.event_id = t.event_id AND i.type = 'card')
                                                                  AS filas_si_se_unen_en_crudo,
    CAST(1.0 * (SELECT COUNT(*) FROM dbo.Tiros t
                  JOIN dbo.Incidentes i ON i.event_id = t.event_id AND i.type = 'card')
              / (SELECT COUNT(*) FROM dbo.Tiros) AS decimal(6,2)) AS factor_de_inflado;
GO


/* 6.5  CUADRE DE TOTALES DE TIROS. El total agregado en la capa intermedia
        debe coincidir con un conteo directo sobre dbo.Tiros, aplicando el
        mismo filtro de tanda de penales (S2). */
PRINT '6.5  Cuadre de totales de tiros (agregado vs conteo directo)';

WITH Directo AS (
    SELECT CASE WHEN t.home = 1 THEN p.home_team ELSE p.away_team END AS seleccion,
           COUNT(*) AS tiros
    FROM dbo.Tiros t
    JOIN dbo.Partidos p ON p.event_id = t.event_id
    WHERE ISNULL(t.sit,'') <> 'shootout' AND t.home IS NOT NULL
    GROUP BY CASE WHEN t.home = 1 THEN p.home_team ELSE p.away_team END
)
SELECT ps.seleccion,
       SUM(ps.tiros) AS tiros_agregados,
       d.tiros       AS tiros_conteo_directo,
       CASE WHEN SUM(ps.tiros) = d.tiros THEN 'OK' ELSE 'ERROR' END AS veredicto
FROM #PartidoSeleccion ps
JOIN Directo d ON d.seleccion = ps.seleccion
GROUP BY ps.seleccion, d.tiros
ORDER BY ps.seleccion;
GO


/* 6.6  CUADRE DEL MARCADOR. Los goles a favor y en contra acumulados deben
        coincidir con la suma del marcador oficial corregido (S1 y S3). */
PRINT '6.6  Cuadre de goles contra el marcador oficial';

WITH Oficial AS (
    SELECT p.home_team AS seleccion,
           p.home_score + COALESCE(p.extra_time_score_home,0) AS GF,
           p.away_score + COALESCE(p.extra_time_score_away,0) AS GC
    FROM dbo.Partidos p
    UNION ALL
    SELECT p.away_team,
           p.away_score + COALESCE(p.extra_time_score_away,0),
           p.home_score + COALESCE(p.extra_time_score_home,0)
    FROM dbo.Partidos p
)
SELECT ps.seleccion,
       SUM(ps.GF) AS gf_capa, o.GF AS gf_oficial,
       SUM(ps.GC) AS gc_capa, o.GC AS gc_oficial,
       CASE WHEN SUM(ps.GF) = o.GF AND SUM(ps.GC) = o.GC THEN 'OK' ELSE 'ERROR' END AS veredicto
FROM #PartidoSeleccion ps
JOIN (SELECT seleccion, SUM(GF) AS GF, SUM(GC) AS GC FROM Oficial GROUP BY seleccion) o
     ON o.seleccion = ps.seleccion
GROUP BY ps.seleccion, o.GF, o.GC
ORDER BY ps.seleccion;
GO


/* 6.7  CONTRASTE ENTRE DOS FUENTES INDEPENDIENTES DE xG.
        El xG sumado desde dbo.Tiros (una fila por remate) debe coincidir con
        el acumulado de la tabla avanzada dbo.XgMinuto (una fila por minuto).
        Que dos tablas construidas de forma distinta den el mismo numero es la
        mejor validacion de que la agregacion por lado esta bien hecha. */
PRINT '6.7  Contraste de xG: dbo.Tiros vs dbo.XgMinuto (tabla avanzada)';

SELECT seleccion,
       CAST(SUM(xg)           AS decimal(8,3)) AS xg_desde_Tiros,
       CAST(SUM(xg_xgminuto)  AS decimal(8,3)) AS xg_desde_XgMinuto,
       CAST(ABS(SUM(xg) - SUM(xg_xgminuto)) AS decimal(8,4)) AS diferencia_absoluta,
       CASE WHEN ABS(SUM(xg) - SUM(xg_xgminuto)) < 0.05 THEN 'OK: las dos fuentes coinciden'
            ELSE 'REVISAR' END AS veredicto
FROM #PartidoSeleccion
GROUP BY seleccion
ORDER BY seleccion;
GO


/* 6.8  GRANULARIDAD DEL RESULTADO FINAL. La consulta del BLOQUE 4 debe
        devolver exactamente cinco filas, una por seleccion, sin repetidos. */
PRINT '6.8  Granularidad del resultado final: una fila por seleccion';

WITH ResultadoFinal AS (
    SELECT seleccion, COUNT(*) AS partidos
    FROM #PartidoSeleccion GROUP BY seleccion
)
SELECT COUNT(*)                    AS filas_del_resultado_final,
       COUNT(DISTINCT seleccion)   AS selecciones_distintas,
       CASE WHEN COUNT(*) = 5 AND COUNT(*) = COUNT(DISTINCT seleccion)
            THEN 'OK: una fila por seleccion' ELSE 'ERROR' END AS veredicto
FROM ResultadoFinal;
GO


/* 6.9  COBERTURA DE LAS TABLAS AVANZADAS EN EL UNIVERSO ANALIZADO.
        Si algun partido de las cinco selecciones no tuviera Momentum o
        XgMinuto, los promedios de esas metricas estarian sesgados. */
PRINT '6.9  Cobertura de las tablas avanzadas en los 27 partidos analizados';

SELECT
    COUNT(DISTINCT event_id)                                              AS partidos_analizados,
    SUM(CASE WHEN momentum     IS NULL THEN 1 ELSE 0 END)                 AS filas_sin_momentum,
    SUM(CASE WHEN xg_xgminuto  IS NULL THEN 1 ELSE 0 END)                 AS filas_sin_xgminuto,
    SUM(CASE WHEN posesion     IS NULL THEN 1 ELSE 0 END)                 AS filas_sin_estadisticas,
    CASE WHEN SUM(CASE WHEN momentum IS NULL OR xg_xgminuto IS NULL
                        OR posesion IS NULL THEN 1 ELSE 0 END) = 0
         THEN 'OK: cobertura completa' ELSE 'REVISAR' END                 AS veredicto
FROM #PartidoSeleccion;
GO


/* =============================================================================
   BLOQUE 7 -- INTERPRETACION: RESPUESTA A LA PREGUNTA ANALITICA
   (Este bloque es documentacion. Todas las cifras citadas salen de las
   consultas anteriores; entre parentesis se indica cual las produce.)
   =============================================================================

   PREGUNTA
     ¿Como es posible que Colombia dominara el proceso de juego frente a sus
     rivales y aun asi quedara eliminada?

   PRIMERA PARTE: ¿domino de verdad?  SI, y sin ambiguedad.
   Frente a sus propios rivales (BLOQUE 5.0), Colombia gana en los ocho
   indicadores del proceso: duplica los tiros (18,80 contra 8,80), cuadruplica
   los tiros a puerta (6,00 contra 1,40), genera dos veces y media el xG (1,50
   contra 0,59), tiene mas posesion (57,6% contra 42,4%), mas ataques
   peligrosos, mas entradas al ultimo tercio y mas del doble de toques dentro
   del area contraria. Marco 5 goles y recibio 1. La premisa de la pregunta no
   es una impresion: es medible y se confirma.

   SEGUNDA PARTE: ¿por que no alcanzo?  Porque el dominio se rompio en el
   ultimo eslabon de la cadena. Colombia domino en VOLUMEN, no en CALIDAD ni en
   EFICACIA:

     · Volumen  -> el mas alto del grupo comparado: 18,80 tiros por partido,
                   por encima de Espana (17,63) y muy por encima del promedio
                   del torneo (12,44).
     · Calidad  -> la mas baja: 0,0797 de xG por tiro, frente a 0,1349 de
                   Argentina. Muchos remates, pero desde posiciones malas.
     · Eficacia -> la peor: 5,32% de goles por tiro, uno de cada 19 remates,
                   cuando Argentina convierte uno de cada seis.

   La cadena "dominar -> crear ocasiones claras -> convertir" se corta en el
   segundo paso. Colombia acumulo llegadas sin transformarlas en ocasiones de
   alta probabilidad, y el torneo no premia dominar: premia convertir.

   TERCERA PARTE: el proceso NO fallo por atras. La defensa hizo su parte y
   algo mas: recibio 1 gol cuando el xG generado por sus rivales sumaba 2,96,
   una brecha de +1,96 goles a favor (Dimension 5), corroborada de forma
   independiente por la metrica goals_prevented del proveedor (+0,84). Si el
   equilibrio defensivo hubiera sido el de Argentina (-2,02), Colombia habria
   sido eliminada mucho antes.

   Y el desenlace no fue una derrota: Colombia salio en octavos tras un 0-0 con
   Switzerland definido en penales (BLOQUE 4, Salio_por_penales). Ninguna
   metrica de resultado competitivo registra esa salida como derrota. Cerro el
   torneo invicta, con 2,20 puntos por partido y un solo gol recibido en cinco
   partidos.

   RESPUESTA CORTA
     Colombia domino el juego pero no lo convirtio. Su eliminacion no midio su
     capacidad de jugar, midio su capacidad de definir --y, en el ultimo
     partido, la suerte de una tanda de penales.

   -----------------------------------------------------------------------------
   HALLAZGO 1 -- El dominio fue real, pero de volumen y no de calidad
     Metrica          : tiros por partido frente al rival, y xG por tiro.
     Valor observado  : 18,80 tiros por partido contra 8,80 de sus rivales; pero
                        solo 0,0797 de xG por tiro.
     Comparacion      : Argentina disparo 4,4 tiros menos por partido (14,38)
                        con 0,1349 de xG por tiro, un 69% mas de calidad por
                        intento. El promedio del torneo es 0,1035.
     Interpretacion   : Colombia no tuvo un problema de llegada, tuvo un problema
                        de posicion de remate. Duplicar los tiros del rival no
                        sirve si cada tiro vale la mitad; el dominio territorial
                        no se tradujo en ocasiones de alta probabilidad.
     Evidencia SQL    : BLOQUE 5.0 (Colombia frente a sus rivales) y BLOQUE 4,
                        columnas Tiros_por_partido y xG_por_tiro; linea base del
                        torneo en 3.0.

   HALLAZGO 2 -- La conversion es el eslabon exacto donde se rompio la cadena
     Metrica          : goles por tiro y diferencia entre goles reales y xG.
     Valor observado  : 5,32% de goles por tiro --uno de cada 19 remates-- y
                        -2,49 de diferencia entre goles reales (5) y xG (7,49).
     Comparacion      : Argentina convierte el 16,52% y cierra en +3,49; Portugal,
                        con la mitad de tiros que Colombia, convierte el 12,70%.
                        Con la conversion de Portugal, los mismos 94 remates de
                        Colombia habrian sido 12 goles en lugar de 5.
     Interpretacion   : es el unico eslabon del proceso donde Colombia queda
                        ultima. Dominar, crear y convertir son tres pasos
                        distintos: Colombia gana los dos primeros y pierde el
                        tercero, y el torneo solo paga por el tercero.
     Evidencia SQL    : BLOQUE 4, columnas Goles_por_tiro_pct y
                        Dif_goles_menos_xG.

   HALLAZGO 3 -- El proceso no fallo por atras, y no fallo por azar
     Metrica          : brecha defensiva (xG en contra menos goles recibidos),
                        coeficiente de variacion del xG y concentracion del xG.
     Valor observado  : +1,96 goles de brecha defensiva, 0,321 de coeficiente de
                        variacion (el mas bajo del grupo) y 44,0% de
                        concentracion en el top 3 (la mas baja de las cinco).
     Comparacion      : Argentina, finalista, tiene una brecha defensiva de
                        -2,02; Switzerland y Portugal superan el 0,71 de
                        variacion; Portugal concentra el 72,4% de su xG en tres
                        jugadores.
     Interpretacion   : descarta las tres explicaciones alternativas de la
                        eliminacion. No fue la defensa: evito casi dos goles mas
                        de los esperados, y la metrica independiente del
                        proveedor (goals_prevented +0,84) lo confirma. No fue un
                        mal partido: es la seleccion mas regular del grupo. Y no
                        fue una figura que fallo: el peligro estaba repartido.
                        Queda una sola causa en pie, la conversion.
     Evidencia SQL    : DIMENSION 5 (Brecha_defensiva y Goles_evitados_portero),
                        DIMENSION 4 (Coef_variacion_xG) y DIMENSION 6
                        (Concentracion_top3_pct).

   -----------------------------------------------------------------------------
   RECOMENDACIONES

   1. Invertir en finalizacion, no en generacion de ocasiones.
      Colombia ya produce el mayor volumen de tiros del grupo comparado. Cerrar
      la brecha de -2,49 entre goles reales y xG (BLOQUE 4,
      Dif_goles_menos_xG) exige trabajo de definicion y de seleccion de tiro
      --cuando rematar y desde donde--, no mas llegadas. Referencia concreta:
      si Colombia hubiera convertido al 12,70% de Portugal en vez de al 5,32%,
      con los mismos 94 tiros habria marcado 12 goles en lugar de 5.

   2. Medir ese dominio contra rivales de nivel alto antes de darlo por bueno.
      El dominio de 5.0 se construyo frente a Uzbekistan, DR Congo y Ghana. El
      unico rival de entidad, Portugal, termino 0-0. Antes de tratar la
      capacidad de dominar --y la solidez defensiva de +1,96 que la acompana--
      como una fortaleza estructural, hay que medirla contra selecciones del top.

   -----------------------------------------------------------------------------
   EVIDENCIA QUE CUESTIONA NUESTRA PROPIA RECOMENDACION
   (el encargo la exige explicitamente, y esta es la parte que sostiene la
   credibilidad de la consultora)

   a) El dominio es RELATIVO A SUS RIVALES, no al torneo. Colombia gana con
      claridad a quien tuvo enfrente (5.0), pero su xG por partido es 1,499
      frente a 1,288 del promedio del torneo: apenas un 16% por encima, y por
      debajo de Espana (2,049) y Argentina (1,939). Dominar a Uzbekistan no es
      lo mismo que dominar a Francia.

   b) Su dominio tampoco fue del tipo que suele sostenerse. En control
      estructurado Colombia es 4a de cinco en posesion (57,60%) y ultima en
      precision de pases (87,16%). Lo que tuvo fue momentum alto (+10,50, 2o del
      grupo): domino por rafagas, no de forma continua (BLOQUE 4, Dimension 3).

   c) El orden cambia segun como se pondere. En el escenario equilibrado
      Colombia queda 2a de cinco; si se da 60% de peso al resultado competitivo
      cae a 3a; y si se privilegia el proceso ofensivo y de control, cae a 4a
      (consulta 4.1). La recomendacion es robusta bajo un criterio de
      equilibrio, no bajo cualquier criterio.

   d) La muestra es la mitad de la de las finalistas: 5 partidos frente a 8. Un
      solo partido pesa el 20% de cada promedio de Colombia y solo el 12,5% de
      los de Espana o Argentina.

   -----------------------------------------------------------------------------
   LIMITACIONES

   1. Diferencia en la cantidad de partidos jugados (5, 6 y 8). Mitigada usando
      exclusivamente tasas por partido, por tiro y porcentajes (S5), pero una
      muestra de 5 partidos sigue siendo pequena y sensible a un resultado.

   2. La calidad del rival no se controla. Una brecha defensiva positiva puede
      venir de una buena defensa o de delanteros rivales poco efectivos. El
      dataset no trae efectividad historica de conversion de los rivales, asi
      que no es posible aislar cual de las dos causas domina.

   3. Valores nulos en xG: hay tiros con dbo.Tiros.xg NULL (consulta 1.4). Se
      neutralizan con COALESCE(xg, 0), lo que subestima levemente el xG
      acumulado de las selecciones afectadas.

   4. La convencion de signo de dbo.Momentum no esta documentada por el
      proveedor: se infirio comparando partidos de marcador muy desigual (S6).
      Es una inferencia razonable, no una certeza.

   5. Decisiones metodologicas propias, no estandares del proveedor: tratar
      'Match for 3rd place' al nivel de 'Semifinals' (S7) y aplicar el criterio
      3-1-0 tambien en las eliminatorias (BLOQUE 2). Ambas estan declaradas y
      cualquiera de las dos podria definirse de otro modo.

   6. Calidad de datos en dbo.Jugadores: unos pocos player_id de dbo.Tiros no
      existen en la tabla de convocados, porque esta es la lista previa al
      torneo. Por eso el xG de Argentina agregado por jugador (15,23) difiere en
      un 1,8% del agregado por equipo (15,51). No afecta a Colombia, cuyos dos
      totales coinciden exactamente (7,49).

   7. Inconsistencia del proveedor detectada al validar: el partido 8362
      (Netherlands-Morocco) tiene remates marcados como 'shootout' en dbo.Tiros
      pero no registra tanda en dbo.Partidos. Queda fuera de nuestro universo
      comparado, pero advierte que las dos tablas no siempre concuerdan.

   8. Correlacion no es causalidad. Que Colombia combine momentum alto con
      posesion baja, o brecha defensiva positiva con rivales modestos, describe
      patrones; no prueba una relacion causal entre esas variables.
   ============================================================================= */


/* =============================================================================
   BLOQUE 8 -- EXPORTACION DEL RESULTADO ANALITICO FINAL
   El entregable Consultora_Resultado_Final.xlsx sale de la consulta del
   BLOQUE 4. Para generarlo desde SSMS:
     1. Ejecutar el archivo completo.
     2. Sobre la cuadricula de resultados del BLOQUE 4: clic derecho >
        "Save Results As..." > CSV, o "Copy with Headers" y pegar en Excel.
     3. En Excel: Datos > Texto en columnas si hiciera falta, y guardar como
        .xlsx con el nombre Consultora_Resultado_Final.xlsx.
   Alternativa reproducible desde linea de comandos (una sola linea):
     sqlcmd -S localhost -E -d MundialDB -i Consultora_Archivo_SQL.sql -s"," -W -o salida.csv
   ============================================================================= */
