--01 Ejercicio practica examen SQL
-- Top 5 pares (id_producto_A, id_producto_B, frecuencia)
SELECT
  dv1.id_producto AS id_producto_A,
  dv2.id_producto AS id_producto_B,
  COUNT(DISTINCT dv1.id_venta) AS frecuencia
FROM detalle_ventas dv1
JOIN detalle_ventas dv2
  ON dv1.id_venta = dv2.id_venta
  AND dv1.id_producto < dv2.id_producto
GROUP BY dv1.id_producto, dv2.id_producto
ORDER BY frecuencia DESC
LIMIT 5;

--02 Ejercicio practica examen SQL
-- fn_ObtenerNivelLealtad: Determina el nivel de lealtad de un cliente basado en su gasto total.
CREATE FUNCTION fn_ObtenerNivelLealtad(p_id_cliente INT)
RETURNS VARCHAR(10)
DETERMINISTIC
BEGIN
    DECLARE gastoTotal DECIMAL(15,2);

    SELECT SUM(total) INTO gastoTotal
    FROM ventas
    WHERE id_cliente = p_id_cliente;

    IF gastoTotal IS NULL THEN
        RETURN 'Nuevo';
    ELSEIF gastoTotal >= 1000 THEN
        RETURN 'Oro';
    ELSEIF gastoTotal >= 300 THEN
        RETURN 'Plata';
    ELSE
        RETURN 'Bronce';
    END IF;
END;

--03 Ejercicio practica examen SQL
-- sp_AplicarDescuentoPorCategoria: Aplica un descuento a todos los productos de una categoría específica.
CREATE PROCEDURE sp_AplicarDescuentoPorCategoria(
    IN p_id_categoria INT,
    IN p_porcentaje_descuento DECIMAL(5,4)  -- ejemplo: 0.10 para 10%
)
BEGIN
    -- Validaciones
    IF p_porcentaje_descuento < 0 OR p_porcentaje_descuento > 0.80 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Error: porcentaje_descuento inválido (debe estar entre 0 y 0.80).';
    END IF;

    START TRANSACTION;
    UPDATE productos
    SET precio = ROUND(precio * (1 - p_porcentaje_descuento), 2)
    WHERE id_categoria = p_id_categoria;
    COMMIT;
END;

-- 04 Ejercicio practica examen SQL
-- DROP TRIGGER IF EXISTS trg_controlar_stock_antes_de_venta;

CREATE TRIGGER trg_controlar_stock_antes_de_venta
BEFORE INSERT ON detalle_ventas
FOR EACH ROW
BEGIN
  DECLARE stock_disponible INT;
  SELECT stock INTO stock_disponible FROM productos WHERE id_producto = NEW.id_producto;
  IF stock_disponible < NEW.cantidad THEN
    SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = CONCAT('Error: Stock insuficiente para el producto ', NEW.id_producto, '. (Disponible: ', stock_disponible, ')');
  END IF;
END;

-- 05 Ejercicio practica examen SQL
-- Evento para archivar ventas antiguas

CREATE TABLE ventas_historicas (
    id_venta_historial INT AUTO_INCREMENT PRIMARY KEY,
    id_cliente INT,
    fecha_venta DATE,
    estado VARCHAR(50),
    total DECIMAL(10,2)
);


create event evt_archivar_ventas_antiguas
on schedule every 1 month
starts '2024-07-01 00:00:00'    
do
BEGIN
    START TRANSACTION;

    INSERT INTO ventas_historicas (id_cliente, fecha_venta, estado, total)
    SELECT id_cliente, fecha_venta, estado, total
    FROM ventas
    WHERE (estado = 'Entregado' OR estado = 'Cancelado')
      AND fecha_venta < DATE_SUB(CURDATE(), INTERVAL 5 YEAR);

    DELETE FROM ventas
    WHERE (estado = 'Entregado' OR estado = 'Cancelado')
      AND fecha_venta < DATE_SUB(CURDATE(), INTERVAL 5 YEAR);

    COMMIT;
END;


----- Apartir de aqui son ejemplos de que podria ser el examen -----
-- 15 Eventos útiles para examen (cada uno numerado)
-- Nota: asegúrate de tener SET GLOBAL event_scheduler = ON; antes de ejecutar.

-- 01 Evento: Genera reporte semanal de ventas por sucursal
CREATE EVENT IF NOT EXISTS evt_weekly_sales_by_branch
ON SCHEDULE EVERY 1 WEEK
DO
BEGIN
  INSERT INTO reporte_ventas_semanales (fecha_reporte, total_ventas, cantidad_ventas, productos_vendidos)
  SELECT NOW(), COALESCE(SUM(v.total),0), COALESCE(COUNT(DISTINCT v.id_venta),0), COALESCE(SUM(dv.cantidad),0)
  FROM ventas v
  LEFT JOIN detalle_ventas dv ON v.id_venta = dv.id_venta;
END;

-- 02 Evento: Marca promociones expiradas
CREATE EVENT IF NOT EXISTS evt_hourly_expire_promos
ON SCHEDULE EVERY 1 HOUR
DO
BEGIN
  UPDATE promociones SET estado = 'expirada' WHERE estado = 'activa' AND fecha_fin IS NOT NULL AND fecha_fin < NOW();
END;

-- 03 Evento: Limpieza diaria de tablas temporales
CREATE EVENT IF NOT EXISTS evt_daily_cleanup_temp
ON SCHEDULE EVERY 1 DAY
DO
  DELETE FROM temp_ventas WHERE fecha_creacion < NOW() - INTERVAL 2 DAY;

-- 04 Evento: Genera lista diaria de reabastecimiento
CREATE EVENT IF NOT EXISTS evt_daily_reorder_suggestions
ON SCHEDULE EVERY 1 DAY
DO
BEGIN
  DELETE FROM productos_a_reabastecer WHERE fecha_generacion < NOW() - INTERVAL 7 DAY;
  INSERT INTO productos_a_reabastecer(id_producto, stock_actual, cantidad_recomendada)
  SELECT p.id_producto, p.stock, GREATEST(0, 10 - p.stock)
  FROM productos p
  WHERE p.stock < 10;
END;

-- 05 Evento: Recalcula niveles de lealtad nocturno
CREATE EVENT IF NOT EXISTS evt_nightly_recalculate_loyalty
ON SCHEDULE EVERY 1 DAY
DO
BEGIN
  DELETE FROM resumen_gastos_clientes;
  INSERT INTO resumen_gastos_clientes (id_cliente, total_gastado)
  SELECT v.id_cliente, SUM(dv.cantidad * dv.precio_unitario_congelado)
  FROM ventas v JOIN detalle_ventas dv USING (id_venta)
  GROUP BY v.id_cliente;
  UPDATE clientes c JOIN resumen_gastos_clientes r ON c.id_cliente = r.id_cliente
  SET c.nivel_lealtad = CASE WHEN r.total_gastado < 500000 THEN 'Bronce'
                             WHEN r.total_gastado BETWEEN 500000 AND 1000000 THEN 'Plata'
                             ELSE 'Oro' END;
END;

-- 06 Evento: Archivado mensual de logs
CREATE EVENT IF NOT EXISTS evt_monthly_archive_logs
ON SCHEDULE EVERY 1 MONTH
DO
BEGIN
  INSERT INTO logs_historico SELECT * FROM logs WHERE fecha < NOW() - INTERVAL 6 MONTH;
  DELETE FROM logs WHERE fecha < NOW() - INTERVAL 6 MONTH;
END;

-- 07 Evento: Backup diario de tablas críticas (lógico)
CREATE EVENT IF NOT EXISTS evt_daily_backup_critical
ON SCHEDULE EVERY 1 DAY
DO
BEGIN
  INSERT INTO clientes_backup SELECT id_cliente,id_ciudad,nombre,apellido,email,contrasenia,direccion_envio,fecha_registro,nivel_lealtad,activo,NOW() FROM clientes;
  INSERT INTO ventas_backup SELECT id_venta,id_cliente,fecha_venta,estado,total,NOW() FROM ventas;
END;

-- 08 Evento: Purga semanal de registros marcados como eliminados
CREATE EVENT IF NOT EXISTS evt_weekly_purge_soft_deleted
ON SCHEDULE EVERY 1 WEEK
DO
BEGIN
  DELETE FROM clientes WHERE fecha_eliminacion IS NOT NULL AND fecha_eliminacion < NOW() - INTERVAL 30 DAY;
  DELETE FROM productos WHERE fecha_eliminacion IS NOT NULL AND fecha_eliminacion < NOW() - INTERVAL 30 DAY;
END;

-- 09 Evento: Limpia carritos abandonados cada 6 horas
CREATE EVENT IF NOT EXISTS evt_cleanup_abandoned_carts
ON SCHEDULE EVERY 6 HOUR
DO
BEGIN
  DELETE FROM carrito WHERE estado = 'abandonado' AND fecha_agregado < NOW() - INTERVAL 30 DAY;
END;

-- 10 Evento: Genera cupones a clientes VIP mensualmente
CREATE EVENT IF NOT EXISTS evt_monthly_vip_coupons
ON SCHEDULE EVERY 1 MONTH
DO
BEGIN
  INSERT INTO cupones_cumpleanos (id_cliente,codigo,tipo_descuento,valor_descuento,fecha_generacion,fecha_vencimiento,enviado)
  SELECT id_cliente, CONCAT('VIP-',id_cliente,'-',DATE_FORMAT(NOW(),'%Y%m')),'PORCENTAJE',15.0,NOW(),DATE_ADD(NOW(),INTERVAL 30 DAY),FALSE
  FROM resumen_gastos_clientes WHERE total_gastado > 1000000;
END;

-- 11 Evento: Recalcula ranking de productos diario
CREATE EVENT IF NOT EXISTS evt_daily_product_rank
ON SCHEDULE EVERY 1 DAY
DO
BEGIN
  DELETE FROM producto_ranking;
  INSERT INTO producto_ranking (fecha_proceso,id_producto,nombre_producto,ranking,unidades_vendidas_24h,visitas_24h)
  SELECT NOW(), p.id_producto, p.nombre, @r := @r + 1, COALESCE(SUM(dv.cantidad),0),
         (SELECT COUNT(*) FROM visitas v WHERE v.id_producto = p.id_producto AND v.fecha_visita >= NOW() - INTERVAL 24 HOUR)
  FROM (SELECT @r := 0) vars, productos p
  LEFT JOIN detalle_ventas dv ON p.id_producto = dv.id_producto AND EXISTS (SELECT 1 FROM ventas v WHERE v.id_venta = dv.id_venta AND v.fecha_venta >= NOW() - INTERVAL 24 HOUR)
  GROUP BY p.id_producto, p.nombre
  ORDER BY 5 DESC;
END;

-- 12 Evento: Monitorea tamaño DB semanalmente
CREATE EVENT IF NOT EXISTS evt_weekly_db_size_log
ON SCHEDULE EVERY 1 WEEK
DO
BEGIN
  INSERT INTO db_size_log (nombre_db, tamano_mb)
  SELECT table_schema, SUM(data_length + index_length)/1024/1024
  FROM information_schema.tables WHERE table_schema = DATABASE() GROUP BY table_schema;
END;

-- 13 Evento: Detecta actividad fraudulenta cada hora
CREATE EVENT IF NOT EXISTS evt_hourly_detect_fraud
ON SCHEDULE EVERY 1 HOUR
DO
BEGIN
  INSERT INTO alertas_fraude (id_cliente, tipo_patron, valor_patron, descripcion)
  SELECT v.id_cliente, 'Pedidos Fallidos', COUNT(*), CONCAT('Pedidos fallidos en 4h: ',COUNT(*))
  FROM ventas v
  WHERE v.fecha_venta >= NOW() - INTERVAL 4 HOUR AND v.estado IN ('Pendiente de Pago','Cancelado')
  GROUP BY v.id_cliente HAVING COUNT(*) > 3;
END;

-- 14 Evento: Reconstruye índices cada domingo
CREATE EVENT IF NOT EXISTS evt_weekly_optimize
ON SCHEDULE EVERY 1 WEEK
DO
BEGIN
  OPTIMIZE TABLE productos, clientes, ventas, detalle_ventas;
END;

-- 15 Evento: Verifica consistencia de ventas diariamente
CREATE EVENT IF NOT EXISTS evt_daily_check_sales_consistency
ON SCHEDULE EVERY 1 DAY
DO
BEGIN
  INSERT INTO inconsistencias_datos (tipo_inconsistencia, descripcion)
  SELECT 'Venta sin detalle', CONCAT('Venta ID ', v.id_venta, ' sin detalle')
  FROM ventas v LEFT JOIN detalle_ventas dv ON v.id_venta = dv.id_venta
  WHERE dv.id_detalle IS NULL;
END;

-- 15 consultas avanzadas útiles para examen (cada consulta numerada)

-- 01 Top N productos por ingresos (parametrizable)
SELECT p.id_producto, p.nombre, SUM(dv.cantidad * dv.precio_unitario_congelado) AS ingresos
FROM detalle_ventas dv JOIN productos p ON dv.id_producto = p.id_producto
GROUP BY p.id_producto, p.nombre
ORDER BY ingresos DESC
LIMIT 10;

-- 02 Clientes con mayor LTV en periodo dado
SELECT c.id_cliente, CONCAT(c.nombre,' ',c.apellido) AS cliente, SUM(v.total) AS ltv
FROM ventas v JOIN clientes c ON v.id_cliente = c.id_cliente
WHERE v.fecha_venta BETWEEN '2025-01-01' AND '2025-12-31'
GROUP BY c.id_cliente
ORDER BY ltv DESC
LIMIT 5;

-- 03 Tasa de recompra por cohort mensual
WITH first_purchase AS (
  SELECT id_cliente, MIN(DATE(fecha_venta)) AS primera_compra FROM ventas GROUP BY id_cliente
)
SELECT fp.primera_compra AS cohort_inicio, COUNT(DISTINCT v.id_cliente) AS clientes_retenidos
FROM first_purchase fp JOIN ventas v ON v.id_cliente = fp.id_cliente
WHERE DATE(v.fecha_venta) BETWEEN fp.primera_compra AND DATE_ADD(fp.primera_compra, INTERVAL 30 DAY)
GROUP BY fp.primera_compra;

-- 04 Pares de productos frecuentemente comprados juntos (market basket)
SELECT p1.id_producto AS p1, p2.id_producto AS p2, COUNT(*) AS veces
FROM detalle_ventas dv1
JOIN detalle_ventas dv2 ON dv1.id_venta = dv2.id_venta AND dv1.id_producto < dv2.id_producto
JOIN productos p1 ON dv1.id_producto = p1.id_producto
JOIN productos p2 ON dv2.id_producto = p2.id_producto
GROUP BY p1.id_producto, p2.id_producto
ORDER BY veces DESC
LIMIT 20;

-- 05 Tiempo medio entre compras por cliente
SELECT id_cliente, ROUND(AVG(DATEDIFF(next_date, fecha_venta)),0) AS dias_promedio
FROM (
  SELECT v1.id_cliente, v1.fecha_venta, MIN(v2.fecha_venta) AS next_date
  FROM ventas v1 LEFT JOIN ventas v2 ON v1.id_cliente = v2.id_cliente AND v2.fecha_venta > v1.fecha_venta
  GROUP BY v1.id_venta
) t
WHERE next_date IS NOT NULL
GROUP BY id_cliente ORDER BY dias_promedio ASC;

-- 06 Productos con rotación de inventario por categoría
SELECT c.nombre AS categoria, SUM(dv.cantidad) AS unidades_vendidas, AVG(p.stock) AS stock_promedio,
       SUM(dv.cantidad)/NULLIF(AVG(p.stock),0) AS rotacion
FROM detalle_ventas dv
JOIN productos p ON dv.id_producto = p.id_producto
JOIN categorias c ON p.id_categoria = c.id_categoria
GROUP BY c.id_categoria;

-- 07 Detección de anomalías: ventas con total = 0 o negativo
SELECT * FROM ventas WHERE total <= 0;

-- 08 Valor promedio pedido por hora (horas pico)
SELECT HOUR(fecha_venta) AS hora, COUNT(*) AS pedidos, AVG(total) AS ticket_promedio
FROM ventas
GROUP BY hora
ORDER BY pedidos DESC;

-- 09 Productos con baja conversión (muchas visitas, pocas ventas)
SELECT p.id_producto, p.nombre,
       COALESCE(v_visitas.visitas,0) AS visitas, COALESCE(v_compra.compras,0) AS compras,
       COALESCE(v_compra.compras,0)/NULLIF(COALESCE(v_visitas.visitas,0),0) AS tasa_conversion
FROM productos p
LEFT JOIN (
  SELECT id_producto, COUNT(*) AS visitas FROM visitas GROUP BY id_producto
) v_visitas ON p.id_producto = v_visitas.id_producto
LEFT JOIN (
  SELECT id_producto, SUM(cantidad) AS compras FROM detalle_ventas GROUP BY id_producto
) v_compra ON p.id_producto = v_compra.id_producto
ORDER BY tasa_conversion ASC NULLS LAST
LIMIT 50;

-- 10 Efecto de promoción: comparar antes/durante/después para una promoción y producto
SELECT periodo, COUNT(*) AS ventas, SUM(total) AS ingresos FROM (
  SELECT v.*, CASE WHEN v.fecha_venta < '2025-10-01' THEN 'Antes'
                   WHEN v.fecha_venta BETWEEN '2025-10-01' AND '2025-10-20' THEN 'Durante'
                   ELSE 'Después' END AS periodo
  FROM ventas v JOIN detalle_ventas dv ON v.id_venta = dv.id_venta
  WHERE dv.id_producto = 1
) t GROUP BY periodo;

-- 11 Análisis geográfico por ciudad: top ciudades por ingresos
SELECT ciu.nombre, SUM(v.total) AS ingresos
FROM ventas v JOIN clientes c ON v.id_cliente = c.id_cliente JOIN ciudades ciu ON c.id_ciudad = ciu.id_ciudad
GROUP BY ciu.id_ciudad ORDER BY ingresos DESC LIMIT 10;

-- 12 Segmentación RFM simple
SELECT c.id_cliente,
  DATEDIFF(CURDATE(), MAX(v.fecha_venta)) AS recencia,
  COUNT(v.id_venta) AS frecuencia,
  SUM(v.total) AS monetario
FROM clientes c LEFT JOIN ventas v ON c.id_cliente = v.id_cliente
GROUP BY c.id_cliente
ORDER BY monetario DESC LIMIT 50;

-- 13 Productos con margen negativo o muy bajo
SELECT id_producto, nombre, precio, costo, (precio - costo) AS margen FROM productos WHERE precio - costo <= 0;

-- 14 Consulta de inconsistencias: detalle sin venta
SELECT dv.* FROM detalle_ventas dv LEFT JOIN ventas v ON dv.id_venta = v.id_venta WHERE v.id_venta IS NULL;

-- 15 Predicción simple de demanda por media móvil (últimos 3 meses)
SELECT p.id_categoria, p.id_producto, ROUND(AVG(dv.cantidad),0) AS demanda_promedio
FROM detalle_ventas dv JOIN ventas v ON dv.id_venta = v.id_venta JOIN productos p ON dv.id_producto = p.id_producto
WHERE v.fecha_venta >= DATE_SUB(CURDATE(), INTERVAL 3 MONTH)
GROUP BY p.id_producto ORDER BY demanda_promedio DESC LIMIT 20;

-- 15 triggers para examen (incluyen bloque de prueba para cada uno)
DELIMITER $$

-- 01 Trigger: Audita cambios de precio
DROP TRIGGER IF EXISTS trg_audit_precio_producto_after_update$$
CREATE TRIGGER trg_audit_precio_producto_after_update
AFTER UPDATE ON productos FOR EACH ROW
BEGIN
  IF OLD.precio <> NEW.precio THEN
    INSERT INTO log_precio (id_producto, precio_anterior, precio_nuevo) VALUES (NEW.id_producto, OLD.precio, NEW.precio);
  END IF;
END$$
-- Prueba de funcionamiento
UPDATE productos SET precio = precio WHERE id_producto = 1$$

-- 02 Trigger: Verifica stock antes de insertar detalle_ventas
DROP TRIGGER IF EXISTS trg_check_stock_before_insert_detalle_venta$$
CREATE TRIGGER trg_check_stock_before_insert_detalle_venta
BEFORE INSERT ON detalle_ventas FOR EACH ROW
BEGIN
  DECLARE stock_disponible INT;
  SELECT stock INTO stock_disponible FROM productos WHERE id_producto = NEW.id_producto;
  IF stock_disponible < NEW.cantidad THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Stock insuficiente';
  END IF;
END$$
-- Prueba de funcionamiento
-- INSERT INTO detalle_ventas (id_venta,id_producto,cantidad,precio_unitario_congelado) VALUES (1,1,999,1000)$$

-- 03 Trigger: Reduce stock tras venta
DROP TRIGGER IF EXISTS trg_update_stock_after_insert_venta$$
CREATE TRIGGER trg_update_stock_after_insert_venta
AFTER INSERT ON detalle_ventas FOR EACH ROW
BEGIN
  UPDATE productos SET stock = stock - NEW.cantidad WHERE id_producto = NEW.id_producto;
END$$
-- Prueba de funcionamiento
-- INSERT INTO detalle_ventas (id_venta,id_producto,cantidad,precio_unitario_congelado) VALUES (1,1,1,1000)$$

-- 04 Trigger: Impide eliminar categoria con productos
DROP TRIGGER IF EXISTS trg_prevent_delete_categoria_with_products$$
CREATE TRIGGER trg_prevent_delete_categoria_with_products
BEFORE DELETE ON categorias FOR EACH ROW
BEGIN
  IF (SELECT COUNT(*) FROM productos WHERE id_categoria = OLD.id_categoria) > 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No eliminar: categoria con productos';
  END IF;
END$$
-- Prueba de funcionamiento
-- DELETE FROM categorias WHERE id_categoria = 1$$

-- 05 Trigger: Log nuevo cliente
DROP TRIGGER IF EXISTS trg_log_new_customer_after_insert$$
CREATE TRIGGER trg_log_new_customer_after_insert
AFTER INSERT ON clientes FOR EACH ROW
BEGIN
  INSERT INTO log_nuevo_cliente (id_cliente) VALUES (NEW.id_cliente);
END$$
-- Prueba de funcionamiento
-- INSERT INTO clientes (id_ciudad,nombre,apellido,email,contrasenia) VALUES (1,'Prueba','Cliente','prueba@mail.com','p')$$

-- 06 Trigger: Actualiza total_gastado en clientes
DROP TRIGGER IF EXISTS trg_update_total_gastado_cliente$$
CREATE TRIGGER trg_update_total_gastado_cliente
AFTER INSERT ON ventas FOR EACH ROW
BEGIN
  UPDATE clientes SET total_gastado = total_gastado + NEW.total WHERE id_cliente = NEW.id_cliente;
END$$
-- Prueba de funcionamiento
-- INSERT INTO ventas (id_cliente,estado,total) VALUES (1,'Procesando',100)$$

-- 07 Trigger: Actualiza fecha_modificacion en productos
DROP TRIGGER IF EXISTS trg_set_fecha_modificacion_producto$$
CREATE TRIGGER trg_set_fecha_modificacion_producto
BEFORE UPDATE ON productos FOR EACH ROW
BEGIN
  SET NEW.fecha_modificacion = NOW();
END$$
-- Prueba de funcionamiento
-- UPDATE productos SET stock = stock WHERE id_producto = 1$$

-- 08 Trigger: Evita stock negativo
DROP TRIGGER IF EXISTS trg_prevent_negative_stock$$
CREATE TRIGGER trg_prevent_negative_stock
BEFORE UPDATE ON productos FOR EACH ROW
BEGIN
  IF NEW.stock < 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Stock negativo';
  END IF;
END$$
-- Prueba de funcionamiento
-- UPDATE productos SET stock = -1 WHERE id_producto = 1$$

-- 09 Trigger: Capitaliza nombres al insertar clientes
DROP TRIGGER IF EXISTS trg_capitalize_nombre_cliente$$
CREATE TRIGGER trg_capitalize_nombre_cliente
BEFORE INSERT ON clientes FOR EACH ROW
BEGIN
  SET NEW.nombre = CONCAT(UCASE(LEFT(NEW.nombre,1)), LCASE(SUBSTRING(NEW.nombre,2)));
  SET NEW.apellido = CONCAT(UCASE(LEFT(NEW.apellido,1)), LCASE(SUBSTRING(NEW.apellido,2)));
END$$
-- Prueba de funcionamiento
-- INSERT INTO clientes (id_ciudad,nombre,apellido,email,contrasenia) VALUES (1,'maria','lopez','m@mail.com','x')$$

-- 10 Trigger: Recalcula total de venta al cambiar detalle
DROP TRIGGER IF EXISTS trg_recalculate_total_venta_on_detalle_change$$
CREATE TRIGGER trg_recalculate_total_venta_on_detalle_change
AFTER UPDATE ON detalle_ventas FOR EACH ROW
BEGIN
  UPDATE ventas SET total = (SELECT SUM(precio_unitario_congelado * cantidad) FROM detalle_ventas WHERE id_venta = NEW.id_venta) WHERE id_venta = NEW.id_venta;
END$$
-- Prueba de funcionamiento
-- UPDATE detalle_ventas SET cantidad = 2 WHERE id_detalle = 1$$

-- 11 Trigger: Log cambios de estado en ventas
DROP TRIGGER IF EXISTS trg_log_order_status_change$$
CREATE TRIGGER trg_log_order_status_change
AFTER UPDATE ON ventas FOR EACH ROW
BEGIN
  IF OLD.estado <> NEW.estado THEN
    INSERT INTO log_estado_pedido (id_venta, old_estado, new_estato) VALUES (NEW.id_venta, OLD.estado, NEW.estado);
  END IF;
END$$
-- Prueba de funcionamiento
-- UPDATE ventas SET estado = 'Enviado' WHERE id_venta = 1$$

-- 12 Trigger: Bloquea precio 0 o negativo
DROP TRIGGER IF EXISTS trg_prevent_price_zero_or_less$$
CREATE TRIGGER trg_prevent_price_zero_or_less
BEFORE INSERT ON productos FOR EACH ROW
BEGIN
  IF NEW.precio <= 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Precio invalido';
  END IF;
END$$
-- Prueba de funcionamiento
-- INSERT INTO productos (nombre,descripcion,precio,costo,stock,sku,id_categoria,id_proveedor) VALUES ('T','d',0,1,1,'S',1,1)$$

-- 13 Trigger: Inserta alerta cuando stock baja de umbral
DROP TRIGGER IF EXISTS trg_send_stock_alert_on_low_stock$$
CREATE TRIGGER trg_send_stock_alert_on_low_stock
AFTER UPDATE ON productos FOR EACH ROW
BEGIN
  IF OLD.stock >= 5 AND NEW.stock < 5 THEN
    INSERT INTO alertas_stock (id_producto, stock_actual, mensaje) VALUES (NEW.id_producto, NEW.stock, CONCAT('Stock bajo: ', NEW.nombre));
  END IF;
END$$
-- Prueba de funcionamiento
-- UPDATE productos SET stock = 3 WHERE id_producto = 1$$

-- 14 Trigger: Archiva venta al eliminarla
DROP TRIGGER IF EXISTS trg_archive_deleted_venta$$
CREATE TRIGGER trg_archive_deleted_venta
BEFORE DELETE ON ventas FOR EACH ROW
BEGIN
  INSERT INTO ventas_archivadas (id_venta, id_cliente, fecha_venta, estado, total) VALUES (OLD.id_venta, OLD.id_cliente, OLD.fecha_venta, OLD.estado, OLD.total);
END$$
-- Prueba de funcionamiento
-- DELETE FROM ventas WHERE id_venta = 999 -- (usar ID de prueba) $$

-- 15 Trigger: Evita self-referral en clientes
DROP TRIGGER IF EXISTS trg_prevent_self_referral$$
CREATE TRIGGER trg_prevent_self_referral
BEFORE INSERT ON clientes FOR EACH ROW
BEGIN
  IF NEW.id_cliente_referido IS NOT NULL AND NEW.id_cliente_referido = NEW.id_cliente THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Self referral no permitido';
  END IF;
END$$
-- Prueba de funcionamiento
-- INSERT INTO clientes (id_ciudad,id_cliente,nombre,apellido,email,contrasenia,id_cliente_referido) VALUES (1,999,'x','y','x@y.com','p',999)$$

DELIMITER ;

-- 15 funciones útiles para examen

DELIMITER $$

-- 01 Calcula total de una venta (ya vista)
CREATE FUNCTION fn_total_venta(idVenta INT) RETURNS DECIMAL(12,2) DETERMINISTIC
BEGIN
  DECLARE total DECIMAL(12,2);
  SELECT IFNULL(SUM(cantidad * precio_unitario_congelado),0) INTO total FROM detalle_ventas WHERE id_venta = idVenta;
  RETURN total;
END$$

-- 02 Devuelve stock disponible
CREATE FUNCTION fn_stock_producto(idProd INT) RETURNS INT DETERMINISTIC
BEGIN
  DECLARE s INT;
  SELECT IFNULL(stock,0) INTO s FROM productos WHERE id_producto = idProd;
  RETURN s;
END$$

-- 03 Precio actual
CREATE FUNCTION fn_precio_producto(idProd INT) RETURNS DECIMAL(10,2) DETERMINISTIC
BEGIN
  DECLARE p DECIMAL(10,2);
  SELECT IFNULL(precio,0) INTO p FROM productos WHERE id_producto = idProd;
  RETURN p;
END$$

-- 04 Calcula margen unitario
CREATE FUNCTION fn_margen_producto(idProd INT) RETURNS DECIMAL(10,2) DETERMINISTIC
BEGIN
  DECLARE margen DECIMAL(10,2);
  SELECT IFNULL(precio - costo,0) INTO margen FROM productos WHERE id_producto = idProd;
  RETURN margen;
END$$

-- 05 Averigua si cliente es VIP por gasto
CREATE FUNCTION fn_es_vip(idCliente INT) RETURNS BOOLEAN DETERMINISTIC
BEGIN
  DECLARE gasto DECIMAL(12,2);
  SELECT IFNULL(SUM(total),0) INTO gasto FROM ventas WHERE id_cliente = idCliente;
  RETURN gasto >= 1000000;
END$$

-- 06 Última fecha de compra
CREATE FUNCTION fn_ultima_compra(idCliente INT) RETURNS DATETIME DETERMINISTIC
BEGIN
  DECLARE f DATETIME;
  SELECT MAX(fecha_venta) INTO f FROM ventas WHERE id_cliente = idCliente;
  RETURN f;
END$$

-- 07 Días desde última compra
CREATE FUNCTION fn_dias_desde_ultima_compra(idCliente INT) RETURNS INT DETERMINISTIC
BEGIN
  RETURN DATEDIFF(CURDATE(), DATE(fn_ultima_compra(idCliente)));
END$$

-- 08 Formatea nombre completo
CREATE FUNCTION fn_nombre_completo(idCliente INT) RETURNS VARCHAR(200) DETERMINISTIC
BEGIN
  DECLARE nc VARCHAR(200);
  SELECT CONCAT(nombre,' ',apellido) INTO nc FROM clientes WHERE id_cliente = idCliente;
  RETURN IFNULL(nc,'Desconocido');
END$$

-- 09 Valida email básico
CREATE FUNCTION fn_email_valido(email VARCHAR(100)) RETURNS BOOLEAN DETERMINISTIC
BEGIN
  RETURN email LIKE '%_@_%._%';
END$$

-- 10 Calcula costo envio simple por peso asumido
CREATE FUNCTION fn_costo_envio(idVenta INT) RETURNS DECIMAL(10,2) DETERMINISTIC
BEGIN
  DECLARE peso DECIMAL(10,2);
  SELECT IFNULL(SUM(1 * cantidad),0) INTO peso FROM detalle_ventas WHERE id_venta = idVenta;
  RETURN CASE WHEN peso <=5 THEN 5000 WHEN peso <=20 THEN 10000 ELSE 20000 END;
END$$

-- 11 Convierte monto con tasa
CREATE FUNCTION fn_convertir_moneda(monto DECIMAL(12,2), tasa DECIMAL(10,4)) RETURNS DECIMAL(12,2) DETERMINISTIC
BEGIN
  RETURN ROUND(monto * tasa,2);
END$$

-- 12 Calcula IVA
CREATE FUNCTION fn_calcular_iva(total DECIMAL(12,2)) RETURNS DECIMAL(12,2) DETERMINISTIC
BEGIN
  RETURN ROUND(total * 0.19,2);
END$$

-- 13 Stock total por categoria
CREATE FUNCTION fn_stock_por_categoria(idCat INT) RETURNS INT DETERMINISTIC
BEGIN
  DECLARE s INT;
  SELECT IFNULL(SUM(stock),0) INTO s FROM productos WHERE id_categoria = idCat;
  RETURN s;
END$$

-- 14 Estima dias de entrega por ciudad
CREATE FUNCTION fn_estimar_entrega(ciudad VARCHAR(100)) RETURNS INT DETERMINISTIC
BEGIN
  IF ciudad LIKE '%Cúcuta%' THEN RETURN 2;
  ELSEIF ciudad LIKE '%Bogotá%' THEN RETURN 3;
  ELSE RETURN 7;
  END IF;
END$$

-- 15 Genera SKU simple
CREATE FUNCTION fn_generar_sku(nom VARCHAR(100), idCat INT) RETURNS VARCHAR(50) DETERMINISTIC
BEGIN
  RETURN CONCAT(UPPER(LEFT(nom,3)),'-',LPAD(idCat,3,'0'),'-',FLOOR(RAND()*9000)+1000);
END$$

DELIMITER ;

-- 15 procedimientos almacenados para examen (incluyen validaciones básicas)
DELIMITER $$

-- 01 Crea venta segura (con stock check y detalle)
CREATE PROCEDURE sp_realizar_venta_safe(
  IN p_id_cliente INT, IN p_items JSON -- JSON: [{"id_producto":1,"cantidad":2},...]
)
BEGIN
  DECLARE v_total DECIMAL(12,2) DEFAULT 0;
  DECLARE v_id_venta INT;
  DECLARE i INT DEFAULT 0;
  DECLARE arr_len INT;
  SET arr_len = JSON_LENGTH(p_items);
  START TRANSACTION;
  -- validar stock de todos los items
  WHILE i < arr_len DO
    IF (SELECT stock FROM productos WHERE id_producto = JSON_EXTRACT(p_items, CONCAT('$[',i,'].id_producto'))) < JSON_EXTRACT(p_items, CONCAT('$[',i,'].cantidad')) THEN
      ROLLBACK;
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Stock insuficiente en alguno de los productos';
    END IF;
    SET i = i + 1;
  END WHILE;
  -- crear venta
  INSERT INTO ventas (id_cliente, estado, total) VALUES (p_id_cliente, 'Procesando', 0);
  SET v_id_venta = LAST_INSERT_ID();
  SET i = 0;
  WHILE i < arr_len DO
    INSERT INTO detalle_ventas (id_venta, id_producto, cantidad, precio_unitario_congelado)
    VALUES (v_id_venta,
            JSON_EXTRACT(p_items, CONCAT('$[',i,'].id_producto')),
            JSON_EXTRACT(p_items, CONCAT('$[',i,'].cantidad')),
            (SELECT precio FROM productos WHERE id_producto = JSON_EXTRACT(p_items, CONCAT('$[',i,'].id_producto'))));
    SET v_total = v_total + (SELECT precio FROM productos WHERE id_producto = JSON_EXTRACT(p_items, CONCAT('$[',i,'].id_producto'))) * JSON_EXTRACT(p_items, CONCAT('$[',i,'].cantidad'));
    UPDATE productos SET stock = stock - JSON_EXTRACT(p_items, CONCAT('$[',i,'].cantidad')) WHERE id_producto = JSON_EXTRACT(p_items, CONCAT('$[',i,'].id_producto'));
    SET i = i + 1;
  END WHILE;
  UPDATE ventas SET total = v_total WHERE id_venta = v_id_venta;
  COMMIT;
  SELECT v_id_venta AS id_venta, v_total AS total;
END$$

-- 02 Ajusta stock manual y registra motivo
CREATE PROCEDURE sp_ajustar_stock(p_id_producto INT, p_nuevo_stock INT, p_motivo VARCHAR(255))
BEGIN
  DECLARE v_anterior INT;
  SELECT stock INTO v_anterior FROM productos WHERE id_producto = p_id_producto;
  UPDATE productos SET stock = p_nuevo_stock WHERE id_producto = p_id_producto;
  INSERT INTO log_precio (id_producto, precio_anterior, precio_nuevo, fecha_cambio) -- reutilizo log_precio para registro simple
  VALUES (p_id_producto, v_anterior, p_nuevo_stock, NOW());
  SELECT v_anterior AS stock_anterior, p_nuevo_stock AS stock_nuevo;
END$$

-- 03 Registra cliente seguro (valida email único)
CREATE PROCEDURE sp_registrar_cliente(p_id_ciudad INT, p_nombre VARCHAR(50), p_apellido VARCHAR(50), p_email VARCHAR(100), p_contra VARCHAR(255))
BEGIN
  IF (SELECT COUNT(*) FROM clientes WHERE email = p_email) > 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Email ya registrado';
  END IF;
  INSERT INTO clientes (id_ciudad,nombre,apellido,email,contrasenia) VALUES (p_id_ciudad,p_nombre,p_apellido,p_email,p_contra);
  SELECT LAST_INSERT_ID() AS id_cliente;
END$$

-- 04 Genera reporte mensual simplificado
CREATE PROCEDURE sp_reporte_mensual(p_anio INT, p_mes INT)
BEGIN
  SELECT v.id_venta, CONCAT(c.nombre,' ',c.apellido) AS cliente, v.fecha_venta, v.estado, v.total
  FROM ventas v JOIN clientes c ON v.id_cliente = c.id_cliente
  WHERE YEAR(v.fecha_venta) = p_anio AND MONTH(v.fecha_venta) = p_mes;
END$$

-- 05 Marca pedido como enviado y notifica (simulado)
CREATE PROCEDURE sp_marcar_enviado(p_id_venta INT)
BEGIN
  UPDATE ventas SET estado = 'Enviado', fecha_venta = NOW() WHERE id_venta = p_id_venta;
  INSERT INTO log_estado_pedido (id_venta, old_estado, new_estato) VALUES (p_id_venta, 'Procesando', 'Enviado');
END$$

-- 06 Fusiona cuentas (segura)
CREATE PROCEDURE sp_fusionar_cuentas(p_principal INT, p_duplicado INT)
BEGIN
  START TRANSACTION;
  UPDATE ventas SET id_cliente = p_principal WHERE id_cliente = p_duplicado;
  DELETE FROM clientes WHERE id_cliente = p_duplicado;
  COMMIT;
END$$

-- 07 Aplica descuento por categoria
CREATE PROCEDURE sp_aplicar_descuento_categoria(p_id_categoria INT, p_pct DECIMAL(5,2))
BEGIN
  IF p_pct <= 0 OR p_pct >= 100 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Porcentaje invalido';
  END IF;
  UPDATE productos SET precio = ROUND(precio * (1 - p_pct/100),2) WHERE id_categoria = p_id_categoria;
END$$

-- 08 Procesa devolución y crea nota de crédito
CREATE PROCEDURE sp_procesar_devolucion(p_id_venta INT, p_id_producto INT, p_cant INT)
BEGIN
  DECLARE v_prec DECIMAL(10,2);
  SELECT precio_unitario_congelado INTO v_prec FROM detalle_ventas WHERE id_venta = p_id_venta AND id_producto = p_id_producto LIMIT 1;
  UPDATE productos SET stock = stock + p_cant WHERE id_producto = p_id_producto;
  UPDATE detalle_ventas SET cantidad = cantidad - p_cant WHERE id_venta = p_id_venta AND id_producto = p_id_producto;
  UPDATE ventas SET total = total - (v_prec * p_cant) WHERE id_venta = p_id_venta;
END$$

-- 09 Actualiza promedio de calificación de un producto
CREATE PROCEDURE sp_actualizar_promedio_calif(p_id_producto INT)
BEGIN
  UPDATE productos SET promedio_calificacion = (SELECT IFNULL(AVG(calificacion),0) FROM reseñas WHERE id_producto = p_id_producto) WHERE id_producto = p_id_producto;
END$$

-- 10 Genera archivo backup de ventas (tabla backup)
CREATE PROCEDURE sp_backup_ventas()
BEGIN
  INSERT INTO ventas_backup (id_venta,id_cliente,fecha_venta,estado,total,fecha_backup)
  SELECT id_venta,id_cliente,fecha_venta,estado,total,NOW() FROM ventas;
END$$

-- 11 Lista productos a reabastecer (procedimiento que devuelve filas)
CREATE PROCEDURE sp_listar_reabastecer()
BEGIN
  SELECT id_producto, nombre, stock, GREATEST(0,10-stock) AS falta FROM productos WHERE stock < 10;
END$$

-- 12 Elimina cliente de forma segura (anonimiza)
CREATE PROCEDURE sp_anonimizar_cliente(p_id_cliente INT)
BEGIN
  UPDATE clientes SET nombre = 'Cliente', apellido = 'Anonimo', email = CONCAT('anon_',p_id_cliente,'@anon.com'), contrasenia = 'X' WHERE id_cliente = p_id_cliente;
END$$

-- 13 Mueve productos entre categorias (seguro)
CREATE PROCEDURE sp_mover_productos_categoria(p_from INT, p_to INT)
BEGIN
  UPDATE productos SET id_categoria = p_to WHERE id_categoria = p_from;
END$$

-- 14 Calcula KPIs mensuales simples e inserta en kpis_mensuales
CREATE PROCEDURE sp_calcular_kpis_mes(p_anio INT, p_mes INT)
BEGIN
  DECLARE inicio DATE; SET inicio = STR_TO_DATE(CONCAT(p_anio,'-',LPAD(p_mes,2,'0'),'-01'),'%Y-%m-%d');
  INSERT INTO kpis_mensuales (mes_kpi, ingresos_netos, cantidad_ventas, productos_vendidos)
  SELECT inicio, COALESCE(SUM(v.total),0), COALESCE(COUNT(v.id_venta),0), COALESCE(SUM(dv.cantidad),0)
  FROM ventas v LEFT JOIN detalle_ventas dv ON v.id_venta = dv.id_venta
  WHERE DATE(v.fecha_venta) >= inicio AND DATE(v.fecha_venta) < DATE_ADD(inicio, INTERVAL 1 MONTH);
END$$

-- 15 Notifica productos con baja rotacion (inserta en alertas_stock)
CREATE PROCEDURE sp_alerta_baja_rotacion()
BEGIN
  INSERT INTO alertas_stock (id_producto, stock_actual, mensaje)
  SELECT p.id_producto, p.stock, CONCAT('Baja rotación: ', p.nombre)
  FROM productos p
  LEFT JOIN detalle_ventas dv ON p.id_producto = dv.id_producto AND dv.id_venta >= NOW() - INTERVAL 6 MONTH
  GROUP BY p.id_producto HAVING SUM(dv.cantidad) < 5;
END$$

DELIMITER ;

-- =============================================
-- PROYECTO E-COMMERCE: NUEVAS IDEAS DE EXAMEN
-- Consultas, Funciones, Triggers, Procedimientos y Eventos
-- =============================================

-- =============================================
-- 1. CONSULTAS AVANZADAS
-- =============================================

-- 01. Clientes sin compras
SELECT nombre, apellido, email
FROM clientes
WHERE id_cliente NOT IN (SELECT DISTINCT id_cliente FROM ventas);

-- 02. Proveedores con más de 10 productos activos
SELECT p.id_proveedor, p.nombre, COUNT(prod.id_producto) AS total_productos
FROM proveedores p
JOIN productos prod ON p.id_proveedor = prod.id_proveedor
WHERE prod.activo = TRUE
GROUP BY p.id_proveedor
HAVING total_productos > 10;

-- 03. Promedio de precio por categoría
SELECT c.nombre AS categoria, ROUND(AVG(p.precio), 2) AS precio_promedio
FROM categorias c
JOIN productos p ON c.id_categoria = p.id_categoria
GROUP BY c.nombre;

-- 04. Top 5 clientes con más compras en el último mes
SELECT c.nombre, c.apellido, SUM(v.total) AS total_compras
FROM ventas v
JOIN clientes c ON c.id_cliente = v.id_cliente
WHERE MONTH(v.fecha_venta) = MONTH(CURDATE())
GROUP BY c.id_cliente
ORDER BY total_compras DESC
LIMIT 5;

-- 05. Stock total de productos por proveedor
SELECT pr.nombre, SUM(p.stock) AS total_stock
FROM productos p
JOIN proveedores pr ON p.id_proveedor = pr.id_proveedor
GROUP BY pr.nombre;

-- 06. Ventas promedio por cliente
SELECT id_cliente, ROUND(AVG(total), 2) AS venta_promedio
FROM ventas
GROUP BY id_cliente;

-- 07. Clientes con ventas canceladas
SELECT DISTINCT c.nombre, c.apellido, v.estado
FROM clientes c
JOIN ventas v ON c.id_cliente = v.id_cliente
WHERE v.estado = 'Cancelado';

-- 08. Producto más caro de cada categoría
SELECT c.nombre AS categoria, p.nombre AS producto, p.precio
FROM productos p
JOIN categorias c ON c.id_categoria = p.id_categoria
WHERE p.precio = (SELECT MAX(p2.precio) FROM productos p2 WHERE p2.id_categoria = p.id_categoria);

-- 09. Productos que nunca fueron vendidos
SELECT nombre FROM productos
WHERE id_producto NOT IN (SELECT DISTINCT id_producto FROM detalle_ventas);

-- 10. Ingresos totales por proveedor
SELECT pr.nombre AS proveedor, SUM(dv.precio_unitario_congelado * dv.cantidad) AS ingresos
FROM detalle_ventas dv
JOIN productos p ON dv.id_producto = p.id_producto
JOIN proveedores pr ON p.id_proveedor = pr.id_proveedor
GROUP BY pr.nombre;

-- 11. Clientes con más de 3 pedidos pendientes
SELECT c.nombre, COUNT(v.id_venta) AS pedidos_pendientes
FROM ventas v
JOIN clientes c ON v.id_cliente = c.id_cliente
WHERE v.estado = 'Pendiente de Pago'
GROUP BY c.id_cliente
HAVING pedidos_pendientes > 3;

-- 12. Promedio de días entre compras por cliente
SELECT id_cliente, AVG(DATEDIFF(fecha_venta, LAG(fecha_venta) OVER (PARTITION BY id_cliente ORDER BY fecha_venta))) AS promedio_dias
FROM ventas;

-- 13. Ganancia neta por venta
SELECT v.id_venta, SUM((dv.precio_unitario_congelado - p.costo) * dv.cantidad) AS ganancia
FROM ventas v
JOIN detalle_ventas dv ON v.id_venta = dv.id_venta
JOIN productos p ON p.id_producto = dv.id_producto
GROUP BY v.id_venta;

-- 14. Clientes que gastaron más que el promedio general
SELECT nombre, apellido, total_gastado
FROM clientes
WHERE total_gastado > (SELECT AVG(total_gastado) FROM clientes);

-- 15. Stock total por categoría
SELECT c.nombre AS categoria, SUM(p.stock) AS stock_total
FROM categorias c
JOIN productos p ON c.id_categoria = p.id_categoria
GROUP BY c.nombre;


-- =============================================
-- 2. FUNCIONES DEFINIDAS POR EL USUARIO (UDF)
-- =============================================

CREATE FUNCTION fn_CalcularGananciaProducto(id INT) RETURNS DECIMAL(10,2)
RETURN (SELECT precio - costo FROM productos WHERE id_producto = id);

CREATE FUNCTION fn_ClienteTieneVentas(id INT) RETURNS BOOLEAN
RETURN EXISTS(SELECT 1 FROM ventas WHERE id_cliente = id);

CREATE FUNCTION fn_ProductoEnPeligro(id INT) RETURNS BOOLEAN
RETURN (SELECT stock < 5 FROM productos WHERE id_producto = id);

CREATE FUNCTION fn_ClienteEsVIP(id INT) RETURNS BOOLEAN
RETURN (SELECT total_gastado > 1000 FROM clientes WHERE id_cliente = id);

CREATE FUNCTION fn_ObtenerCorreoProveedor(id INT) RETURNS VARCHAR(100)
RETURN (SELECT email_contacto FROM proveedores WHERE id_proveedor = (SELECT id_proveedor FROM productos WHERE id_producto = id));

CREATE FUNCTION fn_CalcularPromedioComprasCliente(id INT) RETURNS DECIMAL(10,2)
RETURN (SELECT AVG(total) FROM ventas WHERE id_cliente = id);

CREATE FUNCTION fn_TotalVentasPorCategoria(id INT) RETURNS DECIMAL(12,2)
RETURN (SELECT SUM(v.total)
        FROM ventas v
        JOIN detalle_ventas dv ON v.id_venta = dv.id_venta
        JOIN productos p ON p.id_producto = dv.id_producto
        WHERE p.id_categoria = id);

CREATE FUNCTION fn_CalcularMargenBeneficio(id INT) RETURNS DECIMAL(5,2)
RETURN (SELECT ROUND(((precio - costo)/precio)*100,2) FROM productos WHERE id_producto = id);

CREATE FUNCTION fn_TiempoDesdeUltimaCompra(id INT) RETURNS INT
RETURN (SELECT DATEDIFF(CURDATE(), MAX(fecha_venta)) FROM ventas WHERE id_cliente = id);

CREATE FUNCTION fn_ProductoEsRentable(id INT) RETURNS BOOLEAN
RETURN (SELECT (precio > costo * 1.2) FROM productos WHERE id_producto = id);


-- =============================================
-- 3. TRIGGERS
-- =============================================

CREATE TRIGGER trg_check_minimum_price_before_insert
BEFORE INSERT ON productos
FOR EACH ROW
BEGIN
  IF NEW.precio < 100 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El precio debe ser mayor o igual a 100';
  END IF;
END;

CREATE TRIGGER trg_auto_activate_new_product
BEFORE INSERT ON productos
FOR EACH ROW
BEGIN
  SET NEW.activo = TRUE;
END;

CREATE TRIGGER trg_log_stock_cero
AFTER UPDATE ON productos
FOR EACH ROW
BEGIN
  IF NEW.stock = 0 THEN
    INSERT INTO alertas_stock (id_producto, stock_actual, mensaje)
    VALUES (NEW.id_producto, 0, 'Stock agotado');
  END IF;
END;


-- =============================================
-- 4. PROCEDIMIENTOS ALMACENADOS
-- =============================================

CREATE PROCEDURE sp_ListarProductosSinStock()
BEGIN
  SELECT * FROM productos WHERE stock = 0;
END;

CREATE PROCEDURE sp_ReabastecerProducto(IN id INT, IN cantidad INT)
BEGIN
  UPDATE productos SET stock = stock + cantidad WHERE id_producto = id;
END;

CREATE PROCEDURE sp_CalcularGananciaTotal()
BEGIN
  SELECT SUM((dv.precio_unitario_congelado - p.costo) * dv.cantidad) AS ganancia_total
  FROM detalle_ventas dv
  JOIN productos p ON dv.id_producto = p.id_producto;
END;

CREATE PROCEDURE sp_ClientesInactivosMes()
BEGIN
  SELECT * FROM clientes
  WHERE id_cliente NOT IN (
    SELECT DISTINCT id_cliente FROM ventas WHERE fecha_venta >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)
  );
END;


-- =============================================
-- 5. EVENTOS PROGRAMADOS
-- =============================================

CREATE EVENT evt_eliminar_ventas_canceladas_mes
ON SCHEDULE EVERY 1 MONTH
DO
  DELETE FROM ventas WHERE estado = 'Cancelado' AND fecha_venta < DATE_SUB(CURDATE(), INTERVAL 30 DAY);

CREATE EVENT evt_reporte_ganancias_semanal
ON SCHEDULE EVERY 1 WEEK
DO
  INSERT INTO reporte_ganancias (fecha_reporte, ganancia_total)
  SELECT NOW(), SUM((dv.precio_unitario_congelado - p.costo) * dv.cantidad)
  FROM detalle_ventas dv
  JOIN productos p ON dv.id_producto = p.id_producto;

