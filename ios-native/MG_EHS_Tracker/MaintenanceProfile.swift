import Foundation

/// Plan d’entretien MG EHS (repris à l’identique de la web app).
enum MaintenanceProfile {
    static let items: [MaintItem] = [
        MaintItem(id: "m1", name: "Révision annuelle MG (alternance A/B)", important: true, intervalKm: 0, intervalMonths: 12, costLow: 400, costHigh: 550, detail: "Vidange de l’huile moteur et filtre à huile, contrôle des niveaux, des freins, des pneus, de l’éclairage et de la batterie 12 V, lecture des défauts. Annuelle recommandée pour conserver la garantie (retours propriétaires). Intervalle en km à confirmer dans le carnet."),
        MaintItem(id: "m10", name: "Contrôle technique", important: true, intervalKm: 0, intervalMonths: 24, costLow: 80, costHigh: 100, detail: "Contrôle obligatoire par la loi. En France : premier contrôle dans les 6 mois avant les 4 ans de la mise en circulation, puis tous les 2 ans. Tarif libre, ≈ 80–95 € en 2026."),
        MaintItem(id: "m4", name: "Freins : contrôle visuel", important: true, intervalKm: 30000, intervalMonths: 24, costLow: 0, costHigh: 60, detail: "Contrôle de l’épaisseur des plaquettes, de l’état des disques et des flexibles. Sécurité."),
        MaintItem(id: "m13", name: "Plaquettes de frein (remplacement)", important: true, intervalKm: 50000, intervalMonths: 0, costLow: 150, costHigh: 300, detail: "Remplacement des plaquettes quand elles sont usées. Le freinage régénératif de l’hybride les use moins vite."),
        MaintItem(id: "m5", name: "Liquide de frein", important: true, intervalKm: 0, intervalMonths: 24, costLow: 80, costHigh: 140, detail: "Le liquide absorbe l’humidité avec le temps et perd en efficacité. À remplacer tous les 2 ans. Sécurité."),
        MaintItem(id: "m3", name: "Filtre à air", important: true, intervalKm: 30000, intervalMonths: 24, costLow: 40, costHigh: 90, detail: "Filtre à air du moteur thermique : protège le moteur et garde une bonne consommation."),
        MaintItem(id: "m7", name: "Liquide de refroidissement", important: true, intervalKm: 60000, intervalMonths: 48, costLow: 120, costHigh: 250, detail: "Remplacement du liquide du moteur et des circuits associés. Protège contre la surchauffe et la corrosion. À confirmer dans le carnet MG."),
        MaintItem(id: "m8", name: "Bougies d’allumage", important: true, intervalKm: 60000, intervalMonths: 48, costLow: 150, costHigh: 300, detail: "Bougies du moteur essence : démarrage, consommation et performances. À confirmer dans le carnet MG."),
        MaintItem(id: "m2", name: "Filtre habitacle", important: false, intervalKm: 15000, intervalMonths: 12, costLow: 30, costHigh: 70, detail: "Filtre à pollen : qualité de l’air et efficacité de la climatisation. Généralement inclus dans la révision, à changer plus souvent en ville."),
        MaintItem(id: "m11", name: "Mise à jour logicielle (système hybride)", important: false, intervalKm: 0, intervalMonths: 12, costLow: 0, costHigh: 0, detail: "Mise à jour des calculateurs et du système hybride. Souvent réalisée pendant la révision en concession (retours propriétaires)."),
        MaintItem(id: "m6", name: "Pneus : permutation", important: false, intervalKm: 10000, intervalMonths: 6, costLow: 0, costHigh: 40, detail: "Permuter les pneus pour une usure régulière et une meilleure durée de vie. La pression se contrôle dans l’onglet Véhicule."),
        MaintItem(id: "m9", name: "Batterie 12 V : contrôle", important: false, intervalKm: 0, intervalMonths: 24, costLow: 0, costHigh: 60, detail: "Contrôle préventif de la batterie 12 V qui alimente l’électronique et le démarrage du moteur thermique."),
        MaintItem(id: "m12", name: "Câble et prise de recharge : contrôle", important: false, intervalKm: 0, intervalMonths: 12, costLow: 0, costHigh: 0, detail: "Contrôle visuel de la prise de charge, du câble et du chargeur : contacts, gaines et verrouillage."),
    ]
}
