"""Mortalité : table dédiée PertePoule (plusieurs pertes par jour, avec une cause).

Les décès déjà saisis dans les suivis quotidiens (nb_deces / motif_deces) sont recopiés
dans PertePoule avant la suppression de ces deux colonnes : aucune donnée n'est perdue.
"""

import django.core.validators
import django.db.models.deletion
import elevage.models
from django.conf import settings
from django.db import migrations, models


CAUSES = {
    "maladie": "MALADIE", "prédateur": "PREDATEUR", "predateur": "PREDATEUR", "étouffement": "ETOUFFEMENT",
    "etouffement": "ETOUFFEMENT", "picage": "PICAGE", "chaleur": "CHALEUR", "accident": "ACCIDENT",
    "vol": "VOL", "inconnu": "INCONNUE", "inconnue": "INCONNUE",
}


def recopier_deces(apps, schema_editor):
    Suivi = apps.get_model("elevage", "SuiviQuotidien")
    Perte = apps.get_model("elevage", "PertePoule")
    for s in Suivi.objects.filter(nb_deces__gt=0):
        motif = (s.motif_deces or "").strip()
        cause = CAUSES.get(motif.lower())
        Perte.objects.create(
            lot_id=s.lot_id, date=s.date, nombre=s.nb_deces, cause=cause or "INCONNUE",
            commentaire="" if cause or not motif else motif, saisi_par_id=s.saisi_par_id,
        )


def restaurer_deces(apps, schema_editor):
    Suivi = apps.get_model("elevage", "SuiviQuotidien")
    Perte = apps.get_model("elevage", "PertePoule")
    for p in Perte.objects.all():
        s, _ = Suivi.objects.get_or_create(lot_id=p.lot_id, date=p.date)
        s.nb_deces += p.nombre
        s.motif_deces = s.motif_deces or p.get_cause_display()
        s.save(update_fields=["nb_deces", "motif_deces"])


class Migration(migrations.Migration):

    dependencies = [
        ("elevage", "0002_donnees_initiales"),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.CreateModel(
            name="PertePoule",
            fields=[
                (
                    "id",
                    models.BigAutoField(
                        auto_created=True,
                        primary_key=True,
                        serialize=False,
                        verbose_name="ID",
                    ),
                ),
                ("date", models.DateField(default=elevage.models.aujourd_hui)),
                (
                    "nombre",
                    models.PositiveIntegerField(
                        validators=[django.core.validators.MinValueValidator(1)]
                    ),
                ),
                (
                    "cause",
                    models.CharField(
                        choices=[
                            ("MALADIE", "Maladie"),
                            ("PREDATEUR", "Prédateur"),
                            ("ETOUFFEMENT", "Étouffement"),
                            ("PICAGE", "Picage"),
                            ("CHALEUR", "Chaleur"),
                            ("ACCIDENT", "Accident"),
                            ("VOL", "Vol / disparition"),
                            ("INCONNUE", "Cause inconnue"),
                        ],
                        default="INCONNUE",
                        max_length=12,
                    ),
                ),
                ("commentaire", models.TextField(blank=True)),
                (
                    "client_uuid",
                    models.UUIDField(
                        blank=True, editable=False, null=True, unique=True
                    ),
                ),
                ("cree_le", models.DateTimeField(auto_now_add=True)),
                ("modifie_le", models.DateTimeField(auto_now=True)),
                (
                    "lot",
                    models.ForeignKey(
                        on_delete=django.db.models.deletion.CASCADE,
                        related_name="pertes",
                        to="elevage.lot",
                    ),
                ),
                (
                    "saisi_par",
                    models.ForeignKey(
                        blank=True,
                        null=True,
                        on_delete=django.db.models.deletion.SET_NULL,
                        related_name="+",
                        to=settings.AUTH_USER_MODEL,
                    ),
                ),
            ],
            options={
                "verbose_name": "perte de poules",
                "verbose_name_plural": "pertes de poules",
                "ordering": ["-date", "-id"],
            },
        ),
        migrations.RunPython(recopier_deces, restaurer_deces),
        migrations.RemoveField(
            model_name="suiviquotidien",
            name="motif_deces",
        ),
        migrations.RemoveField(
            model_name="suiviquotidien",
            name="nb_deces",
        ),
    ]
