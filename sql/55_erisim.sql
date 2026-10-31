-- yol ağı üzerinden markete erişim

CREATE OR REPLACE FUNCTION konum.markete_uzaklik(kip text, sadece_super boolean)
RETURNS TABLE (dugum bigint, maliyet double precision)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    kenar text;
    filtre text := CASE WHEN sadece_super THEN $f$ WHERE tur = 'super'$f$ ELSE '' END;
BEGIN
    IF kip = 'yaya' THEN
        kenar := format($q$
            SELECT id, source, target, cost, reverse_cost FROM konum.yaya_kenar_m
            UNION ALL
            SELECT -market_id, 0, dugum_yaya, dugum_yaya_m, dugum_yaya_m
            FROM konum.market_yaya %s$q$, filtre);
        RETURN QUERY SELECT dd.node, dd.agg_cost
            FROM pgr_drivingDistance(kenar, 0, 1e9, directed => false) dd
            WHERE dd.node <> 0;
    ELSIF kip = 'arac' THEN
        kenar := format($q$
            SELECT id, source, target, arac_sure_ters_s AS cost, arac_sure_s AS reverse_cost
            FROM ag.kenar
            UNION ALL
            SELECT -mm.market_id, 0, m.dugum_arac, 0, -1
            FROM konum.market_yaya mm JOIN public.market m ON m.id = mm.market_id %s$q$,
            replace(filtre, 'tur', 'mm.tur'));
        RETURN QUERY SELECT dd.node, dd.agg_cost
            FROM pgr_drivingDistance(kenar, 0, 1e9, directed => true) dd
            WHERE dd.node <> 0;
    ELSE
        RAISE EXCEPTION 'kip yaya ya da arac olmalı: %', kip;
    END IF;
END $$;
