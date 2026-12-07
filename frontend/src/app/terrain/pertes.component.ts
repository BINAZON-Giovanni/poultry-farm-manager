import { DatePipe, DecimalPipe } from '@angular/common';
import { Component, OnInit, computed, effect, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ApiService, messageErreur } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { Choix, LotTerrain, PertePoule, TableauTerrain } from '../core/models';
import { NotificationService, aujourdHui, decalerJours } from '../core/notification.service';
import { SyncService } from '../core/sync.service';
import { CompteurComponent } from '../shared/compteur.component';

/** Repli si le tableau de bord n'a jamais été chargé (même liste que le serveur). */
const CAUSES_DEFAUT: Choix[] = [
  { value: 'MALADIE', label: 'Maladie' },
  { value: 'PREDATEUR', label: 'Prédateur' },
  { value: 'ETOUFFEMENT', label: 'Étouffement' },
  { value: 'PICAGE', label: 'Picage' },
  { value: 'CHALEUR', label: 'Chaleur' },
  { value: 'ACCIDENT', label: 'Accident' },
  { value: 'VOL', label: 'Vol / disparition' },
  { value: 'INCONNUE', label: 'Cause inconnue' },
];

const ICONES_CAUSE: Record<string, string> = {
  MALADIE: '🤒', PREDATEUR: '🦊', ETOUFFEMENT: '😮‍💨', PICAGE: '🐓',
  CHALEUR: '🌡️', ACCIDENT: '⚠️', VOL: '🚪', INCONNUE: '❓',
};

interface LignePerte extends PertePoule {
  enAttente?: boolean;
}

/** Déclaration des pertes de poules (mortes, prédateur, vol…). Fonctionne hors-ligne. */
@Component({
  selector: 'app-pertes',
  imports: [FormsModule, DatePipe, DecimalPipe, CompteurComponent],
  template: `
    <div class="entete-page">
      <div>
        <h1>Pertes de poules</h1>
        <p class="muted">Poules mortes, tuées ou disparues : elles sont retirées de l’effectif du lot.</p>
      </div>
    </div>

    <form class="carte" (ngSubmit)="enregistrer()">
      <div class="ligne-entre">
        <h2>{{ edition() ? 'Modifier la perte' : '🪦 Déclarer une perte' }}</h2>
        @if (edition()) { <button type="button" class="btn petit" (click)="annulerEdition()">Annuler</button> }
      </div>

      <label>Lot</label>
      @if (lots().length === 0) {
        <p class="muted">Aucun lot actif.</p>
      } @else {
        <div class="choix-lots">
          @for (l of lots(); track l.id) {
            <button type="button" class="btn choix" [class.selection]="lotId() === l.id" (click)="lotId.set(l.id)"
                    [attr.aria-pressed]="lotId() === l.id">
              <strong>{{ l.nom }}</strong><span class="petit muted">{{ l.effectif | number }} poules</span>
            </button>
          }
        </div>
      }

      <div class="grille deux formulaire-perte">
        <div>
          <label>Nombre de poules perdues</label>
          <app-compteur [(valeur)]="nombre" [min]="1" libelle="poules perdues" />
        </div>
        <div class="champ sans-marge">
          <label for="date-perte">Date</label>
          <input id="date-perte" name="date" type="date" [max]="dateMax()" [(ngModel)]="date" required />
        </div>
      </div>

      <label class="espace-haut">Cause</label>
      <div class="grille-causes" role="radiogroup" aria-label="Cause de la perte">
        @for (c of causes(); track c.value) {
          <button type="button" class="btn cause" role="radio" [attr.aria-checked]="cause() === c.value"
                  [class.selection]="cause() === c.value" (click)="cause.set(c.value)">
            <span class="emoji" aria-hidden="true">{{ icone(c.value) }}</span>{{ c.label }}
          </button>
        }
      </div>

      <div class="champ espace-haut">
        <label for="com-perte">Remarque (facultatif)</label>
        <textarea id="com-perte" name="commentaire" [(ngModel)]="commentaire" rows="2"
                  placeholder="Symptômes, circonstances…"></textarea>
      </div>

      <p class="erreur-texte" role="alert">{{ erreur() }}</p>
      <button class="btn primaire tres-large" type="submit" [disabled]="enCours()">
        {{ enCours() ? 'Enregistrement…' : edition() ? 'Enregistrer la modification' : 'Enregistrer la perte' }}
      </button>
    </form>

    <div class="carte">
      <div class="ligne-entre">
        <h2>30 derniers jours</h2>
        <span class="badge" [class.accent]="total30j() > 0">{{ total30j() }} poule(s)</span>
      </div>
      @if (parCause().length) {
        <div class="resume-causes">
          @for (c of parCause(); track c.cause) {
            <span class="puce">{{ icone(c.cause) }} {{ c.libelle }} <strong>{{ c.nombre }}</strong></span>
          }
        </div>
      }
      @if (lignes().length === 0) {
        <p class="vide">Aucune perte enregistrée. 👍</p>
      } @else {
        <ul class="liste-cartes">
          @for (p of lignes(); track p.id ?? $index) {
            <li>
              <div class="icone-ligne" aria-hidden="true">{{ icone(p.cause) }}</div>
              <div class="contenu-ligne">
                <div class="ligne-entre">
                  <strong>{{ p.nombre }} poule{{ p.nombre > 1 ? 's' : '' }} · {{ p.cause_libelle ?? libelleCause(p.cause) }}</strong>
                  @if (p.enAttente) { <span class="badge jaune">En attente d’envoi</span> }
                </div>
                <div class="petit muted">{{ p.date | date: 'EEE d MMM' }} · {{ p.lot_nom ?? nomLot(p.lot) }}
                  @if (p.saisi_par_nom) { · {{ p.saisi_par_nom }} }</div>
                @if (p.commentaire) { <div class="petit">{{ p.commentaire }}</div> }
              </div>
              @if (!p.enAttente) {
                <div class="actions-ligne">
                  <button type="button" class="btn petit" (click)="modifier(p)">Modifier</button>
                  @if (auth.estAdmin()) {
                    <button type="button" class="btn petit danger-texte" (click)="supprimer(p)">Supprimer</button>
                  }
                </div>
              }
            </li>
          }
        </ul>
      }
    </div>
  `,
})
export class PertesComponent implements OnInit {
  /** Pré-remplissage depuis la saisie du jour : /terrain/pertes?lot=3&date=2026-12-07 */
  readonly lotParam = input<string | undefined>(undefined, { alias: 'lot' });
  readonly dateParam = input<string | undefined>(undefined, { alias: 'date' });

  private api = inject(ApiService);
  private sync = inject(SyncService);
  private notif = inject(NotificationService);
  readonly auth = inject(AuthService);

  readonly lots = signal<LotTerrain[]>([]);
  readonly causes = signal<Choix[]>(CAUSES_DEFAUT);
  readonly pertes = signal<PertePoule[]>([]);
  readonly dateServeur = signal(aujourdHui());
  readonly lotId = signal<number | null>(null);
  readonly nombre = signal(1);
  readonly cause = signal('INCONNUE');
  readonly edition = signal<PertePoule | null>(null);
  date = aujourdHui();
  commentaire = '';
  readonly erreur = signal('');
  readonly enCours = signal(false);

  /** La date du serveur fait foi, même si l'horloge de la tablette diffère. */
  readonly dateMax = computed(() => (this.dateServeur() > aujourdHui() ? this.dateServeur() : aujourdHui()));

  /** Pertes du serveur + pertes encore en attente d'envoi (hors-ligne). */
  readonly lignes = computed<LignePerte[]>(() => {
    const attente: LignePerte[] = this.sync.file()
      .filter((i) => i.methode === 'POST' && i.url === '/api/pertes/')
      .map((i) => ({ ...(i.corps as unknown as PertePoule), enAttente: true }));
    return [...attente, ...this.pertes()].sort((a, b) => b.date.localeCompare(a.date));
  });
  readonly total30j = computed(() => this.lignes().reduce((t, p) => t + p.nombre, 0));
  readonly parCause = computed(() => {
    const m = new Map<string, number>();
    for (const p of this.lignes()) m.set(p.cause, (m.get(p.cause) ?? 0) + p.nombre);
    return [...m.entries()]
      .map(([cause, nombre]) => ({ cause, nombre, libelle: this.libelleCause(cause) }))
      .sort((a, b) => b.nombre - a.nombre);
  });

  constructor() {
    effect(() => {
      this.sync.version();
      this.chargerPertes();
    });
  }

  async ngOnInit() {
    try {
      // Tableau de bord terrain en cache : lots et causes disponibles même hors-ligne
      const t = await this.api.get<TableauTerrain>('/api/tableau-de-bord/terrain/');
      this.lots.set(t.lots);
      if (t.causes_perte?.length) this.causes.set(t.causes_perte);
      this.dateServeur.set(t.date);
      this.date = this.dateParam() ?? t.date;
      const demande = Number(this.lotParam());
      this.lotId.set(t.lots.find((l) => l.id === demande)?.id ?? (t.lots.length === 1 ? t.lots[0].id : null));
    } catch (e) {
      this.erreur.set(messageErreur(e));
    }
  }

  async chargerPertes() {
    try {
      this.pertes.set(await this.api.get<PertePoule[]>('/api/pertes/', { debut: decalerJours(aujourdHui(), -30) }));
    } catch {
      /* hors-ligne sans cache */
    }
  }

  icone(cause: string): string {
    return ICONES_CAUSE[cause] ?? '•';
  }

  libelleCause(cause: string): string {
    return this.causes().find((c) => c.value === cause)?.label ?? cause;
  }

  nomLot(id: number): string {
    return this.lots().find((l) => l.id === id)?.nom ?? '';
  }

  modifier(p: PertePoule) {
    this.edition.set(p);
    this.lotId.set(p.lot);
    this.nombre.set(p.nombre);
    this.cause.set(p.cause);
    this.date = p.date;
    this.commentaire = p.commentaire;
    this.erreur.set('');
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  annulerEdition() {
    this.edition.set(null);
    this.reinitialiser();
  }

  private reinitialiser() {
    this.nombre.set(1);
    this.cause.set('INCONNUE');
    this.commentaire = '';
    this.date = this.dateServeur();
  }

  async enregistrer() {
    this.erreur.set('');
    const lot = this.lotId();
    if (!lot) return this.erreur.set('Choisissez le lot.');
    if (!this.date) return this.erreur.set('Indiquez la date.');
    const corps = { lot, date: this.date, nombre: this.nombre(), cause: this.cause(), commentaire: this.commentaire };
    const enCours = this.edition();
    const libelle = `Perte de ${this.nombre()} poule(s) – ${this.nomLot(lot)}`;
    this.enCours.set(true);
    try {
      const r = enCours?.id
        ? await this.sync.envoyer('PATCH', `/api/pertes/${enCours.id}/`, corps, libelle)
        : await this.sync.envoyer('POST', '/api/pertes/', corps, libelle);
      if (r.enLigne) this.notif.succes(enCours ? 'Perte modifiée ✓' : 'Perte enregistrée ✓');
      else this.notif.info('Hors-ligne : perte gardée sur la tablette, elle sera envoyée automatiquement.');
      this.edition.set(null);
      this.reinitialiser();
      if (r.enLigne) await this.chargerPertes();
    } catch (e) {
      this.erreur.set(messageErreur(e));
    } finally {
      this.enCours.set(false);
    }
  }

  async supprimer(p: PertePoule) {
    if (!p.id || !confirm(`Supprimer la perte de ${p.nombre} poule(s) du ${p.date} ?`)) return;
    try {
      await this.api.delete(`/api/pertes/${p.id}/`);
      this.notif.succes('Perte supprimée');
      if (this.edition()?.id === p.id) this.annulerEdition();
      await this.chargerPertes();
    } catch (e) {
      this.notif.erreur(messageErreur(e));
    }
  }
}
