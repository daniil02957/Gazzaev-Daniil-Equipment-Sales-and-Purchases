-- Схема «звезда». Полное перестроение витрины в одной транзакции.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;

CREATE SCHEMA IF NOT EXISTS equipment_mart;

CREATE TABLE IF NOT EXISTS equipment_mart.dim_date (
    day date PRIMARY KEY,
    year smallint NOT NULL,
    quarter smallint NOT NULL CHECK (quarter BETWEEN 1 AND 4),
    month smallint NOT NULL CHECK (month BETWEEN 1 AND 12)
);

CREATE TABLE IF NOT EXISTS equipment_mart.dim_product (
    product_id integer PRIMARY KEY,
    sku text NOT NULL UNIQUE,
    product_name text NOT NULL,
    category_name text NOT NULL
);

CREATE TABLE IF NOT EXISTS equipment_mart.dim_customer (
    customer_id integer PRIMARY KEY,
    customer_name text NOT NULL
);

CREATE TABLE IF NOT EXISTS equipment_mart.dim_warehouse (
    warehouse_id integer PRIMARY KEY,
    warehouse_code text NOT NULL UNIQUE,
    warehouse_name text NOT NULL,
    city text NOT NULL
);

CREATE TABLE IF NOT EXISTS equipment_mart.fact_shipments (
    order_id integer,
    shipment_no smallint,
    line_no smallint,
    day date NOT NULL REFERENCES equipment_mart.dim_date (day),
    product_id integer NOT NULL REFERENCES equipment_mart.dim_product (product_id),
    customer_id integer NOT NULL REFERENCES equipment_mart.dim_customer (customer_id),
    warehouse_id integer NOT NULL REFERENCES equipment_mart.dim_warehouse (warehouse_id),
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_price_rub numeric(12, 2) NOT NULL CHECK (unit_price_rub >= 0),
    shipment_value_rub numeric(24, 2)
        GENERATED ALWAYS AS (quantity * unit_price_rub) STORED,
    PRIMARY KEY (order_id, shipment_no, line_no)
);

TRUNCATE equipment_mart.fact_shipments,
         equipment_mart.dim_date,
         equipment_mart.dim_product,
         equipment_mart.dim_customer,
         equipment_mart.dim_warehouse;

INSERT INTO equipment_mart.dim_date (day, year, quarter, month)
SELECT dates.day, extract(year FROM dates.day),
       extract(quarter FROM dates.day), extract(month FROM dates.day)
FROM (
    SELECT DISTINCT shipped_on AS day
    FROM equipment.shipments
    WHERE status = 'shipped'
) AS dates;

INSERT INTO equipment_mart.dim_product (product_id, sku, product_name, category_name)
SELECT p.product_id, p.sku, p.product_name, c.category_name
FROM equipment.products AS p
INNER JOIN equipment.categories AS c USING (category_id);

INSERT INTO equipment_mart.dim_customer (customer_id, customer_name)
SELECT customer_id, customer_name FROM equipment.customers;

INSERT INTO equipment_mart.dim_warehouse (warehouse_id, warehouse_code, warehouse_name, city)
SELECT warehouse_id, warehouse_code, warehouse_name, city FROM equipment.warehouses;

INSERT INTO equipment_mart.fact_shipments (
    order_id, shipment_no, line_no, day, product_id, customer_id,
    warehouse_id, quantity, unit_price_rub
)
SELECT sh.order_id, sh.shipment_no, sl.line_no, sh.shipped_on,
       sol.product_id, o.customer_id, sh.warehouse_id, sl.shipped_quantity, sol.unit_price
FROM equipment.shipments AS sh
INNER JOIN equipment.shipment_lines AS sl
    ON (sl.order_id, sl.shipment_no) = (sh.order_id, sh.shipment_no)
INNER JOIN equipment.sales_order_lines AS sol
    ON (sol.order_id, sol.line_no) = (sl.order_id, sl.line_no)
INNER JOIN equipment.sales_orders AS o ON o.order_id = sh.order_id
WHERE sh.status = 'shipped';

-- Сверка групп по дате, товару, покупателю и складу.
-- Ошибка прерывает транзакцию и сохраняет предыдущую версию витрины.
DO $$
BEGIN
    IF EXISTS (
        WITH source_totals AS (
            SELECT sh.shipped_on AS day, sol.product_id, o.customer_id, sh.warehouse_id,
                   count(*) AS line_count,
                   sum(sl.shipped_quantity) AS units,
                   sum(sl.shipped_quantity * sol.unit_price) AS value_rub
            FROM equipment.shipment_lines AS sl
            INNER JOIN equipment.shipments AS sh USING (order_id, shipment_no)
            INNER JOIN equipment.sales_order_lines AS sol USING (order_id, line_no)
            INNER JOIN equipment.sales_orders AS o USING (order_id)
            WHERE sh.status = 'shipped'
            GROUP BY sh.shipped_on, sol.product_id, o.customer_id, sh.warehouse_id
        ),
        mart_totals AS (
            SELECT day, product_id, customer_id, warehouse_id, count(*) AS line_count,
                   sum(quantity) AS units, sum(shipment_value_rub) AS value_rub
            FROM equipment_mart.fact_shipments
            GROUP BY day, product_id, customer_id, warehouse_id
        )
        SELECT 1
        FROM source_totals AS s
        FULL OUTER JOIN mart_totals AS m USING (day, product_id, customer_id, warehouse_id)
        WHERE (s.line_count, s.units, s.value_rub)
            IS DISTINCT FROM (m.line_count, m.units, m.value_rub)
    ) THEN
        RAISE EXCEPTION 'Итоги операционных отгрузок и витрины расходятся';
    END IF;
END;
$$;

COMMIT;

SELECT count(*) AS fact_rows, sum(quantity) AS shipped_units,
       sum(shipment_value_rub) AS shipment_value_rub
FROM equipment_mart.fact_shipments;
