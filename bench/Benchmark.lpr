program Benchmark;

{ Reading and writing speed on a generated set of Kubernetes-style manifests
  (block mappings, sequences, flow collections, quoted strings, literal blocks).

  Build and run from the repository root:
    fpc -O3 -Fusrc -FUbench/lib -FEbench bench/Benchmark.lpr
    bench/Benchmark [size-in-MB]

  Each figure is the best of 5 runs, in MB of YAML per second. }

{$mode objfpc}{$H+}

uses
  SysUtils, Classes, YAML, YAML.Parser, YAML.Emitter, YAML.JSON;

const
  Manifest =
    '---' + #10 +
    'apiVersion: apps/v1' + #10 +
    'kind: Deployment' + #10 +
    'metadata:' + #10 +
    '  name: web-%0:d' + #10 +
    '  namespace: shop' + #10 +
    '  labels: {app: web, tier: frontend, release: "2026.12"}' + #10 +
    'spec:' + #10 +
    '  replicas: %1:d' + #10 +
    '  selector:' + #10 +
    '    matchLabels:' + #10 +
    '      app: web' + #10 +
    '  template:' + #10 +
    '    spec:' + #10 +
    '      containers:' + #10 +
    '        - name: web' + #10 +
    '          image: "registry.example.com/web:1.%0:d"' + #10 +
    '          ports:' + #10 +
    '            - containerPort: 8080' + #10 +
    '              protocol: TCP' + #10 +
    '          env:' + #10 +
    '            - name: LOG_LEVEL' + #10 +
    '              value: ''info''' + #10 +
    '            - name: RATIO' + #10 +
    '              value: "0.75"' + #10 +
    '          resources:' + #10 +
    '            limits: {cpu: 500m, memory: 256Mi}' + #10 +
    '          args: [--port, "8080", --verbose]' + #10 +
    '      config: |' + #10 +
    '        server {' + #10 +
    '          listen 8080;' + #10 +
    '          root /srv/www;' + #10 +
    '        }' + #10;

function BuildInput(ABytes: Integer): string;
var
  Parts: TStringList;
  Size, I: Integer;
  Part: string;
begin
  Parts := TStringList.Create;
  try
    Size := 0;
    I := 0;
    while Size < ABytes do
    begin
      Part := Format(Manifest, [I, I mod 7 + 1]);
      Parts.Add(Part);
      Inc(Size, Length(Part));
      Inc(I);
    end;
    Parts.LineBreak := '';
    Result := Parts.Text;
  finally
    Parts.Free;
  end;
end;

type
  TStep = procedure(const AInput: string; var AState: TObject);

var
  Input, Output: string;
  Stream: TYAMLStream;

procedure ReadEvents(const AInput: string; var AState: TObject);
var
  Parser: TYAMLParser;
begin
  Parser := TYAMLParser.Create(AInput);
  try
    while Parser.Next.Kind <> yevStreamEnd do
      ;
  finally
    Parser.Free;
  end;
end;

procedure ReadTree(const AInput: string; var AState: TObject);
begin
  ParseYAMLAll(AInput).Free;
end;

procedure WriteTree(const AInput: string; var AState: TObject);
begin
  Output := SerializeYAML(Stream);
end;

procedure WriteJSON(const AInput: string; var AState: TObject);
var
  I: Integer;
begin
  for I := 0 to Stream.Count - 1 do
    Output := YAMLToJSON(Stream[I].Root);
end;

procedure Measure(const AName: string; AStep: TStep);
var
  Run: Integer;
  Started, Best, Took: QWord;
  State: TObject;
begin
  Best := High(QWord);
  State := nil;
  for Run := 1 to 5 do
  begin
    Started := GetTickCount64;
    AStep(Input, State);
    Took := GetTickCount64 - Started;
    if Took < Best then
      Best := Took;
  end;
  if Best = 0 then
    Best := 1;
  WriteLn(Format('  %-28s %7.1f MB/s  (%d ms)', [AName, Length(Input) / 1e6 / (Best / 1000), Best]));
end;

var
  MegaBytes: Integer;
begin
  MegaBytes := StrToIntDef(ParamStr(1), 10);
  Input := BuildInput(MegaBytes * 1000000);
  WriteLn(Format('yaml-fp %s, %.1f MB of manifests', [YAMLFPVersion, Length(Input) / 1e6]));
  Measure('read events (TYAMLParser)', @ReadEvents);
  Measure('read tree (ParseYAMLAll)', @ReadTree);
  Stream := ParseYAMLAll(Input);
  try
    Measure('write tree (SerializeYAML)', @WriteTree);
    Measure('write JSON (YAMLToJSON)', @WriteJSON);
  finally
    Stream.Free;
  end;
end.
