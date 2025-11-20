# Kyverno Policy Unit tests

## Overview

Het script unit_tests.sh in de root van deze repository start een aantal unit-tests om de functionaliteit van de Kyverno policies te testen. Deze tests kunnen zowel lokaal (op de commandline of in Visual Studio Code) als in de pipeline van Gitlab worden uitgevoerd.

Het doel van de tests is voor elke policy garanderen dat een aantal voorbeeld manifests wel of niet toegestaan zijn (voor admission hooks), of
dat de verandering aan het manifest werkt zoals bedoeld (voor mutating hooks).

Om te voorkomen dat er een heleboel testresources zijn met veel gezamelijke code, wat lastig is bij het onderhoud van de testsuite, is er een constructie met een base-resource, en patches op dat resource.

## Organisatie van de tests directory

De tests zijn gegroepeerd per policy die in `policies` bestaat. Voor elke `.yaml` file in die directory hoort er een bijbehorende directory onder `tests` te bestaan zonder de `.yaml` postfix (dus `policies/my-policy.yaml` wordt getest in `tests/my-policy`).

### `_base_resources.yaml`

In de root van de tests directory is een file met de naam `_base_resources.yaml` aanwezig. Deze file is een abstractie van meerdere kubernetes resources, met een aantal yaml *anchors* die plekken in de file aangeven die bij het testen veranderd kunnen worden. Kubernetes resources worden aangemaakt onder `items`.

In essentie ziet de file er als volgt uit:

```yaml
apiVersion: v1
kind: List
name: base-resources
items:
  - &pod
    apiVersion: v1
    kind: Pod
    metadata: &pod_metadata
      name: good-pod
    spec: &pod_spec
      containers: &pod_container
      - image: harbor.example.com/alpine
        name: test-container
        resources:
          limits:
            memory: "128Mi"
            cpu: "500m"
```

In dit voorbeeld is er een Pod resource dat getest kan worden. Achter de `metadata` entry staat een yaml-anchor `&pod_metadata`, waarin gerefereerd kan worden in `_resources.yaml` voor verschillende tests (zie hieronder)

## bestanden per test directory
In elke test directory moeten een aantal bestanden aanwezig zijn:

### `_resources.yaml`

`_resources.yaml` bevat patches die op een base resource kunnen worden gedaan voor verschillende tests. Het is in ieder geval handig om elke andere versie een eigen (duidelijke) naam te geven. Hier wordt slim gebruik gemaakt van yaml aliases die refereren naar de anchors in de `_base_resources.yaml`:

```yaml
---
apiVersion: v1
kind: List
name: resources
items:
  - <<: *pod
    metadata:
      <<: *pod_metadata
      name: container-from-not_allowed-registry
    spec:
      <<: *pod_spec
      containers:
      - name: container-0
        image: harbor.nonexample.com/alpine
```

Hier worden een alternatieve versie van het pod-resource gedefinieerd. Behalve de naam (die in de `kyverno-test.yaml` wordt gerefereerd), is een stuk van de spec aangepast met een niet-toegestane image waarde

Let erop dat de yaml operator `<<:` wordt gebruikt, zodat de inhoud van het anchor kan worden aangevuld of overschreven.

De generatie van dit extra ingress resource wordt gedaan in het `unit_tests.sh` script met `yq`, die alles in een tijdelijke directory wegschrijft waar de daadwerkelijke tests uitgevoerd worden.


### `kyverno-test.yaml`

Het bestand `kyverno-test.yaml` bevat de uiteindelijke test setup. Hierin kun je aangeven welk resource wordt getest met welke policy (en rule in die policy), en wat het verwachte resultaat is. Dat bestand ziet er ongeveer zo uit:

```yaml
apiVersion: cli.kyverno.io/v1alpha1
kind: Test
metadata:
  name: test-restrict-container-image-repository
policies:
  - restrict-container-image-repository.yaml
resources:
  - restrict-container-image-repository-resources.yaml
results:
  - kind: Pod
    policy: restrict-image-registries
    rule: validate-registries
    resources:
      - good-pod
    result: pass

  - kind: Pod
    policy: restrict-image-registries
    rule: validate-registries
    resources:
      - container-from-not_allowed-registry
      - initcontainer-from-not_allowed-registry
      - ephemeralcontainer-from-not_allowed-registry
    result: fail
```

In dit bestand wordt eerst gespecificeerd welke bestanden voor policies en resources worden ingeladen (in dit voorbeeld allebei 1 bestand), en dan welke tests worden gedaan. We testen hier Pod resoures en gebruik overal dezelfde policy en de (enige) rule in die policy. Vervolgens doen we vier tests: 1 op de ongepatchte pod zoals die in `_base_resources.yaml` gedefinieerd is (en die komt door deze policy heen), en drie waarvan de namen veranderd zijn, waarvan we verwachten dat ze falen. In de output van het script zie je dat wat onduidelijk terug:

```
 - directory: ./tests/restrict-container-image-repository
    * copying tests/_base_resources.yaml to /var/folders/b2/_65bj0lj5xgfrhtvvhnbypkm0000gn/T/tmp.M6NT9xLXpE/restrict-container-image-repository/restrict-container-image-repository-resources.yaml...
    * copying ./tests/restrict-container-image-repository/kyverno-test.yaml to /var/folders/b2/_65bj0lj5xgfrhtvvhnbypkm0000gn/T/tmp.M6NT9xLXpE/restrict-container-image-repository ...
    * copy policy ./policies/restrict-container-image-repository.yaml to /var/folders/b2/_65bj0lj5xgfrhtvvhnbypkm0000gn/T/tmp.M6NT9xLXpE/restrict-container-image-repository/ ...
    * append lines from ./tests/restrict-container-image-repository/_resources.yaml...
    * use yq to explode files and write to /var/folders/b2/_65bj0lj5xgfrhtvvhnbypkm0000gn/T/tmp.M6NT9xLXpE/restrict-container-image-repository/restrict-container-image-repository-resources.yaml
    * executing Kyverno tests in /var/folders/b2/_65bj0lj5xgfrhtvvhnbypkm0000gn/T/tmp.M6NT9xLXpE/restrict-container-image-repository
        Loading test  ( /var/folders/b2/_65bj0lj5xgfrhtvvhnbypkm0000gn/T/tmp.M6NT9xLXpE/restrict-container-image-repository/kyverno-test.yaml ) ...
      Loading values/variables ...
      Loading policies ...
      Loading resources ...
      Loading exceptions ...
      Applying 1 policy to 4 resources with 0 exceptions ...
      Checking results ...

    │────│───────────────────────────│─────────────────────│─────────────────────────────────────────────────────────────│────────│────────│──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────│
    │ ID │ POLICY                    │ RULE                │ RESOURCE                                                    │ RESULT │ REASON │ MESSAGE                                                                                                                                                                          │
    │────│───────────────────────────│─────────────────────│─────────────────────────────────────────────────────────────│────────│────────│──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────│
    │ 1  │ restrict-image-registries │ validate-registries │ v1/Pod/default/good-pod                                     │ Pass   │ Ok     │ validation rule 'validate-registries' passed.                                                                                                                                    │
    │ 2  │ restrict-image-registries │ validate-registries │ v1/Pod/default/container-from-not_allowed-registry          │ Pass   │ Ok     │ validation error: Images must come from approved registries, harbor.example.com is allowed as source. rule validate-registries failed at path /spec/containers/0/image/          │
    │ 3  │ restrict-image-registries │ validate-registries │ v1/Pod/default/initcontainer-from-not_allowed-registry      │ Pass   │ Ok     │ validation error: Images must come from approved registries, harbor.example.com is allowed as source. rule validate-registries failed at path /spec/initContainers/0/image/      │
    │ 4  │ restrict-image-registries │ validate-registries │ v1/Pod/default/ephemeralcontainer-from-not_allowed-registry │ Pass   │ Ok     │ validation error: Images must come from approved registries, harbor.example.com is allowed as source. rule validate-registries failed at path /spec/ephemeralContainers/0/image/ │
    │────│───────────────────────────│─────────────────────│─────────────────────────────────────────────────────────────│────────│────────│──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────│
    ```

 de test tool vindt dat alle tests geslaagd zijn, wat wil zeggen dat de tests waarvan we verwachten dat ze falen ook daadwerkelijk gefaald zijn.

## globale werking van het script

Het testscript zelf (`unit_tests.sh`) loopt over alle subdirectories van `tests` en doet de volgende stappen:

  1. maak een tijdelijke directory aan
  1. copieer het bestand `_base_resources.yaml` naar deze plek onder de naam `<POLICY>-resources.yaml`
  1. copieer het bestand `_resources.yaml` naar deze plek
  1. copieer de policy zelf naar deze plek
  1. copieer `kyverno-test.yaml` naar deze plek
  1. copieer alle regels na de regel met `items` van `_resources.yaml` en zet die *achter* het bestand `<POLICY>-resources.yaml`
  1. gebruik yq om alle anchors en aliasen te expanden naar een volledige yaml
  1. voer de tests uit op deze directory
