-- osm2pgsql flex betiği: OSM yolları, marketler ve sınırları osm şemasına yazılır

local SEMA = 'osm'

local yol = osm2pgsql.define_table({
    name = 'yol',
    schema = SEMA,
    ids = { type = 'way', id_column = 'way_id' },
    columns = {
        { column = 'highway', type = 'text', not_null = true },
        { column = 'name',    type = 'text' },
        { column = 'tags',    type = 'jsonb' },
        -- yolun düğüm kimlikleri; kavşakları bulmak için gerekli
        { column = 'nodes',   type = 'text', sql_type = 'int8[]', not_null = true },
        { column = 'geom',    type = 'linestring', projection = 4326, not_null = true },
    },
})

local market = osm2pgsql.define_table({
    name = 'market',
    schema = SEMA,
    ids = { type = 'any', type_column = 'osm_type', id_column = 'osm_id' },
    columns = {
        { column = 'shop',  type = 'text', not_null = true },
        { column = 'name',  type = 'text' },
        { column = 'brand', type = 'text' },
        { column = 'tags',  type = 'jsonb' },
        { column = 'geom',  type = 'point', projection = 4326, not_null = true },
    },
})

local sinir = osm2pgsql.define_table({
    name = 'sinir',
    schema = SEMA,
    ids = { type = 'relation', id_column = 'relation_id' },
    columns = {
        { column = 'admin_level', type = 'int', not_null = true },
        { column = 'name',        type = 'text' },
        { column = 'tags',        type = 'jsonb' },
        { column = 'geom',        type = 'multipolygon', projection = 4326, not_null = true },
    },
})

local YOL_DEGIL = {
    proposed = true, construction = true, abandoned = true, disused = true,
    razed = true, platform = true, raceway = true, bus_stop = true,
    rest_area = true, services = true, elevator = true, emergency_bay = true,
}

local MARKET_TURU = { supermarket = true, convenience = true }

local SINIR_SEVIYESI = { ['6'] = true, ['8'] = true }

function osm2pgsql.process_node(object)
    local t = object.tags
    if MARKET_TURU[t.shop] then
        market:insert({
            shop = t.shop, name = t.name, brand = t.brand, tags = t,
            geom = object:as_point(),
        })
    end
end

-- yolları ve bina olarak çizilmiş marketleri al
function osm2pgsql.process_way(object)
    local t = object.tags

    if t.highway and not YOL_DEGIL[t.highway] and t.area ~= 'yes' then
        yol:insert({
            highway = t.highway, name = t.name, tags = t,
            nodes = '{' .. table.concat(object.nodes, ',') .. '}',
            geom = object:as_linestring(),
        })
    end

    if MARKET_TURU[t.shop] and object.is_closed then
        market:insert({
            shop = t.shop, name = t.name, brand = t.brand, tags = t,
            geom = object:as_polygon():centroid(),
        })
    end
end

function osm2pgsql.process_relation(object)
    local t = object.tags

    if t.boundary == 'administrative' and SINIR_SEVIYESI[t.admin_level] then
        sinir:insert({
            admin_level = tonumber(t.admin_level), name = t.name, tags = t,
            geom = object:as_multipolygon(),
        })
    end

    if t.type == 'multipolygon' and MARKET_TURU[t.shop] then
        market:insert({
            shop = t.shop, name = t.name, brand = t.brand, tags = t,
            geom = object:as_multipolygon():centroid(),
        })
    end
end
