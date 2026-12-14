-- Воспроизводимые синтетические данные для новой схемы equipment.
-- Все имена и операции сгенерированы для учебного примера.
BEGIN;
SET LOCAL search_path TO equipment, pg_catalog;

INSERT INTO categories (category_id, category_name)
VALUES (1, 'Сетевое оборудование'),
       (2, 'Серверы'),
       (3, 'Хранение данных'),
       (4, 'Источники питания'),
       (5, 'Рабочие станции'),
       (6, 'Терминалы'),
       (7, 'Кабельное оборудование'),
       (8, 'Измерительные приборы');

INSERT INTO warehouses (warehouse_id, warehouse_code, warehouse_name, city)
VALUES (1, 'WH-MSK', 'Центральный', 'Москва'),
       (2, 'WH-SPB', 'Северный', 'Санкт-Петербург'),
       (3, 'WH-KZN', 'Поволжский', 'Казань'),
       (4, 'WH-EKB', 'Уральский', 'Екатеринбург'),
       (5, 'WH-NVS', 'Сибирский', 'Новосибирск'),
       (6, 'WH-RND', 'Южный', 'Ростов-на-Дону');

INSERT INTO products (product_id, category_id, sku, product_name)
SELECT id,
       1 + (id - 1) % 8,
       'EQ-' || to_char(id, 'FM00000'),
       (ARRAY[
           'Коммутатор', 'Сервер', 'Модуль хранения', 'Источник питания',
           'Рабочая станция', 'Терминал', 'Патч-панель', 'Мультиметр'
       ])[1 + (id - 1) % 8] || ' ' || to_char(id, 'FM000')
FROM generate_series(1, 800) AS n(id);

INSERT INTO customers (customer_id, customer_name, email)
SELECT id,
       'Покупатель ' || to_char(id, 'FM0000'),
       'customer-' || id || '@example.test'
FROM generate_series(1, 4000) AS n(id);

INSERT INTO suppliers (supplier_id, supplier_code, supplier_name)
SELECT id,
       'SUP-' || to_char(id, 'FM000'),
       'Поставщик ' || to_char(id, 'FM000')
FROM generate_series(1, 80) AS n(id);

INSERT INTO sales_orders (order_id, order_number, customer_id, ordered_on, status)
SELECT id,
       'SO-' || to_char(id, 'FM000000'),
       1 + id * 103 % 4000,
       DATE '2025-01-01' + id * 17 % 700,
       CASE
           WHEN id % 20 < 2 THEN 'cancelled'
           WHEN id % 20 < 5 THEN 'open'
           ELSE 'confirmed'
       END
FROM generate_series(1, 80000) AS n(id);

WITH line_data AS (
    SELECT o.order_id,
           ln.line_no,
           1 + (o.order_id * 17 + ln.line_no * 53) % 800 AS product_id,
           2 + (o.order_id * 3 + ln.line_no) % 12 AS quantity
    FROM sales_orders AS o
    CROSS JOIN LATERAL generate_series(1, 2 + o.order_id % 4) AS ln(line_no)
)
INSERT INTO sales_order_lines (order_id, line_no, product_id, quantity, unit_price)
SELECT order_id, line_no, product_id, quantity,
       4000 + product_id * 135 + (order_id + line_no) % 7 * 210 + 99.90
FROM line_data;

WITH order_totals AS (
    SELECT order_id, sum(quantity * unit_price) AS order_amount
    FROM sales_order_lines
    GROUP BY order_id
),
payment_attempts AS (
    SELECT o.order_id, o.ordered_on, part.part_no,
           CASE
               WHEN o.status = 'open' OR (part.part_no = 2 AND o.order_id % 3 = 0)
                   THEN 'pending'
               WHEN o.order_id % 17 = 0 THEN 'failed'
               ELSE 'confirmed'
           END AS payment_status,
           CASE
               WHEN part.part_no = 2 THEN totals.order_amount - round(totals.order_amount * 0.60, 2)
               WHEN o.order_id % 5 = 0 THEN round(totals.order_amount * 0.60, 2)
               WHEN o.order_id % 4 = 0 THEN round(totals.order_amount * 0.70, 2)
               ELSE totals.order_amount
           END AS amount
    FROM sales_orders AS o
    INNER JOIN order_totals AS totals USING (order_id)
    CROSS JOIN LATERAL generate_series(
        1, CASE WHEN o.order_id % 5 = 0 THEN 2 ELSE 1 END
    ) AS part(part_no)
    WHERE o.status <> 'cancelled' AND o.order_id % 11 <> 0
)
INSERT INTO payments (order_id, payment_reference, attempted_on, paid_on, amount, status)
SELECT order_id,
       'PAY-' || order_id || '-' || part_no,
       ordered_on + part_no - 1,
       CASE WHEN payment_status = 'confirmed' THEN ordered_on + part_no END,
       amount, payment_status
FROM payment_attempts;

WITH shipment_data AS (
    SELECT o.order_id, part.shipment_no, o.ordered_on,
           1 + (o.order_id + part.shipment_no) % 6 AS warehouse_id,
           CASE
               WHEN part.shipment_no = 2 AND o.order_id % 3 = 0 THEN 'planned'
               ELSE 'shipped'
           END AS shipment_status
    FROM sales_orders AS o
    CROSS JOIN LATERAL generate_series(
        1, CASE WHEN o.order_id % 5 = 0 THEN 2 ELSE 1 END
    ) AS part(shipment_no)
    WHERE o.status = 'confirmed' AND o.order_id % 9 <> 0
)
INSERT INTO shipments (order_id, shipment_no, warehouse_id, shipped_on, status)
SELECT order_id, shipment_no, warehouse_id,
       CASE WHEN shipment_status = 'shipped'
           THEN ordered_on + (order_id % 7) + shipment_no
       END,
       shipment_status
FROM shipment_data;

INSERT INTO shipment_lines (order_id, shipment_no, line_no, shipped_quantity)
SELECT sh.order_id, sh.shipment_no, sold.line_no,
       CASE
           WHEN sh.order_id % 5 <> 0 THEN sold.quantity
           WHEN sh.shipment_no = 1 THEN (sold.quantity + 1) / 2
           ELSE sold.quantity / 2
       END
FROM shipments AS sh
INNER JOIN sales_order_lines AS sold USING (order_id);

WITH purchase_data AS (
    SELECT id, DATE '2025-01-01' + id * 19 % 700 AS ordered_on
    FROM generate_series(1, 20000) AS n(id)
)
INSERT INTO purchase_orders (
    purchase_id, purchase_number, supplier_id, warehouse_id, ordered_on, received_on, status
)
SELECT id,
       'PO-' || to_char(id, 'FM000000'),
       1 + id * 23 % 80,
       1 + (id * 5 + id / 17) % 6,
       ordered_on,
       CASE WHEN id % 6 <> 0 THEN ordered_on + 1 + id % 10 END,
       CASE WHEN id % 6 <> 0 THEN 'received' ELSE 'ordered' END
FROM purchase_data;

WITH line_data AS (
    SELECT p.purchase_id, ln.line_no,
           1 + (p.purchase_id * 31 + ln.line_no * 73) % 800 AS product_id,
           3 + (p.purchase_id + ln.line_no * 5) % 25 AS quantity
    FROM purchase_orders AS p
    CROSS JOIN LATERAL generate_series(1, 2 + p.purchase_id % 3) AS ln(line_no)
)
INSERT INTO purchase_order_lines (purchase_id, line_no, product_id, quantity, unit_cost)
SELECT purchase_id, line_no, product_id, quantity,
       2900 + product_id * 94 + (purchase_id + line_no) % 5 * 130 + 49.90
FROM line_data;

SELECT setval(pg_get_serial_sequence('categories', 'category_id'), max(category_id)) FROM categories;
SELECT setval(pg_get_serial_sequence('products', 'product_id'), max(product_id)) FROM products;
SELECT setval(pg_get_serial_sequence('customers', 'customer_id'), max(customer_id)) FROM customers;
SELECT setval(pg_get_serial_sequence('suppliers', 'supplier_id'), max(supplier_id)) FROM suppliers;
SELECT setval(pg_get_serial_sequence('warehouses', 'warehouse_id'), max(warehouse_id)) FROM warehouses;
SELECT setval(pg_get_serial_sequence('sales_orders', 'order_id'), max(order_id)) FROM sales_orders;
SELECT setval(pg_get_serial_sequence('purchase_orders', 'purchase_id'), max(purchase_id)) FROM purchase_orders;

COMMIT;

ANALYZE equipment.categories;
ANALYZE equipment.products;
ANALYZE equipment.customers;
ANALYZE equipment.suppliers;
ANALYZE equipment.warehouses;
ANALYZE equipment.sales_orders;
ANALYZE equipment.sales_order_lines;
ANALYZE equipment.payments;
ANALYZE equipment.shipments;
ANALYZE equipment.shipment_lines;
ANALYZE equipment.purchase_orders;
ANALYZE equipment.purchase_order_lines;
