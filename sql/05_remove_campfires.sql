.print ''
.print '=== [5] Removing campfires ==='
DELETE FROM properties WHERE name IN (
    'BP_PL_Crafting_CampFire_C.HasHitGround',
    'BP_PL_Crafting_CampFire_C.SourceItemTemplateID'
);
