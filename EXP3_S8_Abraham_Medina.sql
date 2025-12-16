-- ADMIN CASO 1 **************************************************************************************************
-- LIMPIEZA DE USUARIOS Y ROLES 
DROP USER PRY2205_USER1 CASCADE;
DROP USER PRY2205_USER2 CASCADE;
DROP ROLE PRY2205_ROL_D;
DROP ROLE PRY2205_ROL_P;

-- CREACIÓN DE USUARIOS
CREATE USER PRY2205_USER1
IDENTIFIED BY "Usuario_1111";

CREATE USER PRY2205_USER2
IDENTIFIED BY "Usuario_2222";

-- PRIVILEGIOS BÁSICOS
GRANT CREATE SESSION TO PRY2205_USER1;
GRANT CREATE SESSION TO PRY2205_USER2;

-- CREACIÓN DE ROLES
CREATE ROLE PRY2205_ROL_D;
CREATE ROLE PRY2205_ROL_P;

-- ROL USER1
GRANT CREATE TABLE TO PRY2205_ROL_D;
GRANT CREATE VIEW TO PRY2205_ROL_D;
GRANT CREATE SYNONYM TO PRY2205_ROL_D;

-- ROL USER2
GRANT CREATE TABLE TO PRY2205_ROL_P;
GRANT CREATE SEQUENCE TO PRY2205_ROL_P;
GRANT CREATE TRIGGER TO PRY2205_ROL_P;
GRANT CREATE SYNONYM TO PRY2205_USER2;

-- ASIGNACIÓN DE ROLES
GRANT PRY2205_ROL_D TO PRY2205_USER1;
GRANT PRY2205_ROL_P TO PRY2205_USER2;

ALTER USER PRY2205_USER1 QUOTA UNLIMITED ON DATA;
ALTER USER PRY2205_USER2 QUOTA UNLIMITED ON DATA;

-- ********************************************************************************************************

-- USER1 CASO 1 **************************************************************************************************
-- SE OTORGAN PERMISOS SELECT AL USUARIO PRY2205_USER2 PARA LAS TABLAS BASE,
-- DE MANERA QUE PUEDA CONSULTAR LOS DATOS SIN PERMITIR CAMBIOS EN LA INFORMACIÓN.
GRANT SELECT ON PRY2205_USER1.libro TO PRY2205_USER2;
GRANT SELECT ON PRY2205_USER1.ejemplar TO PRY2205_USER2;
GRANT SELECT ON PRY2205_USER1.prestamo TO PRY2205_USER2;

-- ********************************************************************************************************

-- USER2 CASO 2 **************************************************************************************************
-- SE ELIMINAN LOS SINÓNIMOS EXISTENTES PARA EVITAR ERRORES AL VOLVER A CREARLOS.
DROP SYNONYM libro;
DROP SYNONYM ejemplar;
DROP SYNONYM prestamo;

-- SE CREAN SINÓNIMOS PARA PODER TRABAJAR CON LAS TABLAS DEL USUARIO USER1
-- SIN TENER QUE REFERENCIAR EL ESQUEMA EN CADA CONSULTA.
CREATE SYNONYM libro FOR PRY2205_USER1.libro;
CREATE SYNONYM ejemplar FOR PRY2205_USER1.ejemplar;
CREATE SYNONYM prestamo FOR PRY2205_USER1.prestamo;

-- SE ELIMINA LA TABLA DE CONTROL DE STOCK SI EXISTE PARA PODER RECREARLA
-- CON LOS DATOS ACTUALIZADOS.
DROP TABLE CONTROL_STOCK_LIBROS;

-- SE CREA LA TABLA CONTROL_STOCK_LIBROS A PARTIR DE UNA CONSULTA,
-- CON EL OBJETIVO DE TENER UN RESUMEN DEL ESTADO DE LOS LIBROS Y SU DISPONIBILIDAD.
CREATE TABLE CONTROL_STOCK_LIBROS AS
SELECT
    -- SE GENERA UN ID CORRELATIVO SOLO PARA IDENTIFICAR LOS REGISTROS EN LA TABLA.
    ROW_NUMBER() OVER (ORDER BY l.libroid) AS ID_CONTROL,

    -- IDENTIFICACIÓN Y NOMBRE DEL LIBRO.
    l.libroid                 AS LIBRO_ID,
    l.nombre_libro            AS NOMBRE_LIBRO,

    -- TOTAL DE EJEMPLARES REGISTRADOS PARA CADA LIBRO.
    COUNT(e.ejemplarid)       AS TOTAL_EJEMPLARES,

    -- CANTIDAD DE EJEMPLARES QUE SE ENCUENTRAN ACTUALMENTE EN PRÉSTAMO.
    COUNT(CASE WHEN p.prestamoid IS NOT NULL THEN 1 END) AS EN_PRESTAMO,

    -- CÁLCULO DE EJEMPLARES DISPONIBLES RESTANDO LOS PRESTADOS AL TOTAL.
    COUNT(e.ejemplarid)
      - COUNT(CASE WHEN p.prestamoid IS NOT NULL THEN 1 END) AS DISPONIBLES,

    -- PORCENTAJE DE EJEMPLARES EN PRÉSTAMO RESPECTO DEL TOTAL.
    ROUND(
        COUNT(CASE WHEN p.prestamoid IS NOT NULL THEN 1 END) * 100 / COUNT(e.ejemplarid)
    ) AS PORCENTAJE_PRESTAMO,

    -- SE MARCA EL STOCK COMO CRÍTICO CUANDO HAY 2 O MENOS EJEMPLARES DISPONIBLES.
    CASE
        WHEN (COUNT(e.ejemplarid) - COUNT(CASE WHEN p.prestamoid IS NOT NULL THEN 1 END)) > 2
        THEN 'S'
        ELSE 'N'
    END AS STOCK_CRITICO
FROM libro l
JOIN ejemplar e
    ON l.libroid = e.libroid

-- SE USA LEFT JOIN PARA CONSIDERAR TAMBIÉN LOS EJEMPLARES QUE NO ESTÁN EN PRÉSTAMO.
LEFT JOIN prestamo p
    ON p.libroid = e.libroid
   AND p.ejemplarid = e.ejemplarid

-- SE FILTRAN LOS PRÉSTAMOS CORRESPONDIENTES AL AÑO COMPLETO DE HACE DOS AÑOS
-- Y SOLO LOS REALIZADOS POR LOS EMPLEADOS SOLICITADOS.
    AND p.fecha_inicio BETWEEN
    TRUNC(ADD_MONTHS(SYSDATE, -24), 'YYYY')
    AND ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -1)
    AND p.empleadoid IN (150, 180, 190)

-- SE AGRUPA POR LIBRO PARA OBTENER LOS TOTALES CORRECTOS.
GROUP BY l.libroid, l.nombre_libro

-- SE ASEGURA QUE SOLO SE CONSIDEREN REGISTROS CON DATOS VÁLIDOS.
HAVING MIN(p.empleadoid) IS NOT NULL
   AND MIN(p.fecha_inicio) IS NOT NULL

ORDER BY l.libroid;

-- CONSULTA PARA REVISAR LOS RESULTADOS GENERADOS ORDENADOS POR ID_CONTROL.
SELECT * FROM CONTROL_STOCK_LIBROS ORDER BY ID_CONTROL;

-- ********************************************************************************************************

-- USER1 CASO 3 **************************************************************************************************
-- SE ELIMINA LA VISTA EXISTENTE PARA EVITAR CONFLICTOS AL RECREARLA.
DROP VIEW VW_DETALLE_MULTAS;

-- SE CREA UNA NUEVA VISTA PARA CENTRALIZAR EL CÁLCULO DE MULTAS POR ATRASO,
-- FACILITANDO EL MANTENIMIENTO Y EVITANDO REPETIR LA MISMA LÓGICA EN OTRAS CONSULTAS.
CREATE VIEW VW_DETALLE_MULTAS AS
SELECT
    p.prestamoid                           AS ID_PRESTAMO,
    a.nombre || ' ' || a.apaterno || ' ' || a.amaterno AS NOMBRE_ALUMNO,
    c.descripcion                           AS NOMBRE_CARRERA,
    l.libroid                               AS ID_LIBRO,
    TO_CHAR(l.precio, '$999G999G999')       AS VALOR_LIBRO,
    p.fecha_termino                          AS FECHA_TERMINO,
    p.fecha_entrega                          AS FECHA_ENTREGA,

    -- CÁLCULO DE DÍAS DE ATRASO: SE UTILIZA UN CASE PARA QUE SOLO SE CALCULE
    -- EL ATRASO SI REALMENTE HUBO UNA ENTREGA FUERA DE PLAZO.
    CASE 
        WHEN p.fecha_entrega > p.fecha_termino THEN 
            p.fecha_entrega - p.fecha_termino
        ELSE 0
    END                                     AS DIAS_ATRASO,

    -- CÁLCULO DE LA MULTA: 3% DEL VALOR DEL LIBRO POR CADA DÍA DE ATRASO.
    TO_CHAR(
        CASE 
            WHEN p.fecha_entrega > p.fecha_termino THEN
                (p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio
            ELSE 0
        END,
    '$999G999G999')                         AS VALOR_MULTA,

    -- REBAJA POR CARRERA: SE APLICA UN DESCUENTO DIFERENTE SEGÚN LA CARRERA DEL ALUMNO.
    TO_CHAR(
        CASE 
            WHEN p.fecha_entrega > p.fecha_termino THEN
                CASE c.carreraid
                    WHEN 180 THEN ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) * 0.06
                    WHEN 320 THEN ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) * 0.07
                    WHEN 160 THEN ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) * 0.04
                    WHEN 220 THEN ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) * 0.02
                    ELSE 0
                END
            ELSE 0
        END,
    '$999G999G999') AS PORCENTAJE_REBAJA_MULTA,

    -- CÁLCULO DE LA MULTA FINAL, RESTANDO EL DESCUENTO A LA MULTA ORIGINAL.
    TO_CHAR(
        CASE 
            WHEN p.fecha_entrega > p.fecha_termino THEN
                ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) -
                CASE c.carreraid
                    WHEN 180 THEN ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) * 0.06
                    WHEN 320 THEN ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) * 0.07
                    WHEN 160 THEN ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) * 0.04
                    WHEN 220 THEN ((p.fecha_entrega - p.fecha_termino) * 0.03 * l.precio) * 0.02
                    ELSE 0
                END
            ELSE 0
        END,
    '$999G999G999') AS VALOR_REBAJADO

FROM prestamo p
JOIN alumno a
    ON p.alumnoid = a.alumnoid
JOIN carrera c
    ON a.carreraid = c.carreraid
JOIN libro l
    ON p.libroid = l.libroid

-- FILTRAMOS LOS PRÉSTAMOS DE LOS ÚLTIMOS 24 MESES PARA LIMITAR LA CANTIDAD DE DATOS.
WHERE p.fecha_termino BETWEEN ADD_MONTHS(TRUNC(SYSDATE), -24) AND TRUNC(SYSDATE)
  AND p.fecha_entrega > p.fecha_termino

ORDER BY p.fecha_entrega DESC;

-- CONSULTA PARA VERIFICAR LOS RESULTADOS DE LA VISTA.
SELECT * FROM PRY2205_USER1.VW_DETALLE_MULTAS;

-- CREACIÓN DE ÍNDICES PARA MEJORAR EL RENDIMIENTO EN LAS CONSULTAS.
CREATE INDEX IDX_PRESTAMO_FECHA_TERMINO
ON prestamo(fecha_termino);

CREATE INDEX IDX_PRESTAMO_ALUMNO
ON prestamo(alumnoid);

CREATE INDEX IDX_PRESTAMO_LIBRO
ON prestamo(libroid);

CREATE INDEX IDX_ALUMNO_CARRERA
ON alumno(carreraid);

-- ********************************************************************************************************

