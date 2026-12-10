program Benchmark;

{ Reading and writing speed on a generated set of Kubernetes-style manifests
  (block mappings, sequences, flow collections, quoted strings, literal blocks).

  Build and run from the repository root:
    fpc -O3 -Fusrc -FUbench/lib -FEbench bench/Benchmark.lpr
    bench/Benchmark [size-in-MB] [manifests|single|lookup|small|output-text|output-stream]

  Each figure uses the median of five runs. The heap peak is the FPC
  allocator's high-water mark for the whole process. }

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

function BuildInput(ABytes: Integer; ASingleDocument: Boolean): string;
var
  Parts: TStringList;
  Size, I: Integer;
  Part, Template: string;
begin
  Template := Manifest;
  if ASingleDocument then
  begin
    { Place the same manifests in a sequence inside one document. }
    Template := Copy(Template, 5, Length(Template) - 5);
    Template := '- ' + StringReplace(Template, #10, #10 + '  ', [rfReplaceAll]) + #10;
  end;
  Parts := TStringList.Create;
  try
    Size := 0;
    I := 0;
    while Size < ABytes do
    begin
      Part := Format(Template, [I, I mod 7 + 1]);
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
  TStep = procedure;

  TCountingStream = class(TStream)
  public
    TotalBytes: Int64;
    function Write(const Buffer; Count: Longint): Longint; override;
  end;

var
  Input, Output: string;
  Stream: TYAMLStream;
  LookupMap: TYAMLMapping;
  LookupKey: string;
  Repetitions: Integer;

procedure ReadEvents;
var
  Parser: TYAMLParser;
begin
  Parser := TYAMLParser.Create(Input);
  try
    while Parser.Next.Kind <> yevStreamEnd do
      ;
  finally
    Parser.Free;
  end;
end;

procedure ReadTree;
var
  I: Integer;
begin
  for I := 1 to Repetitions do
    ParseYAMLAll(Input).Free;
end;

procedure WriteTree;
begin
  Output := SerializeYAML(Stream);
end;

procedure WriteJSON;
var
  I: Integer;
begin
  for I := 0 to Stream.Count - 1 do
    Output := YAMLToJSON(Stream[I].Root);
end;

procedure Lookup;
var
  I, Hits: Integer;
begin
  Hits := 0;
  for I := 1 to Repetitions do
  begin
    if LookupMap.Find(LookupKey) <> nil then
      Inc(Hits);
    if LookupMap.Find('missing') <> nil then
      Inc(Hits);
  end;
  if Hits <> Repetitions then
    raise Exception.Create('unexpected lookup result');
end;

function MedianTime(AStep: TStep): QWord;
var
  Runs: array[0..4] of QWord;
  I, J: Integer;
  Started, Elapsed: QWord;
begin
  FillChar(Runs, SizeOf(Runs), 0);
  for I := 0 to High(Runs) do
  begin
    Started := GetTickCount64;
    AStep;
    Elapsed := GetTickCount64 - Started;
    J := I;
    while (J > 0) and (Runs[J - 1] > Elapsed) do
    begin
      Runs[J] := Runs[J - 1];
      Dec(J);
    end;
    Runs[J] := Elapsed;
  end;
  Result := Runs[2];
  if Result = 0 then
    Result := 1;
end;

procedure Measure(const AName: string; AStep: TStep);
var
  Elapsed: QWord;
begin
  Elapsed := MedianTime(AStep);
  WriteLn(Format('  %-28s %7.1f MB/s  (%d ms)',
    [AName, Length(Input) * Repetitions / 1000.0 / Elapsed, Elapsed]));
end;

procedure BenchmarkLookups(ASize: Integer);
var
  I: Integer;
begin
  LookupMap := TYAMLMapping.Create;
  try
    for I := 1 to ASize do
      LookupMap.Append(YAMLString('key-' + IntToStr(I)), YAMLInteger(I));
    LookupKey := 'key-' + IntToStr(ASize);
    WriteLn(Format('  %d keys, %d hit/miss pairs: %d ms',
      [ASize, Repetitions, MedianTime(@Lookup)]));
  finally
    LookupMap.Free;
  end;
end;

function TCountingStream.Write(const Buffer; Count: Longint): Longint;
begin
  Inc(TotalBytes, Count);
  Result := Count;
end;

procedure BenchmarkOutput(AMegaBytes: Integer; AUseStream: Boolean);
const
  DocumentBytes = 16384;
var
  Emitter: TYAMLEmitter;
  Destination: TCountingStream;
  I, DocCount: Integer;
  Value: string;

  procedure Emit(AKind: TYAMLEventKind; const AValue: string = '');
  var
    Event: TYAMLEvent;
  begin
    Event := Default(TYAMLEvent);
    Event.Kind := AKind;
    Event.Value := AValue;
    Event.Implicit := True;
    Emitter.Emit(Event);
  end;

begin
  DocCount := AMegaBytes * 1000000 div DocumentBytes;
  Value := StringOfChar('x', DocumentBytes);
  Destination := TCountingStream.Create;
  Emitter := nil;
  try
    if AUseStream then
      Emitter := TYAMLEmitter.Create(Destination, DefaultYAMLEmitOptions)
    else
      Emitter := TYAMLEmitter.Create;
    Emit(yevStreamStart);
    for I := 1 to DocCount do
    begin
      Emit(yevDocumentStart);
      Emit(yevScalar, Value);
      Emit(yevDocumentEnd);
    end;
    Emit(yevStreamEnd);
    if not AUseStream then
      Destination.TotalBytes := Length(Emitter.Text);
    WriteLn('  ', DocCount, ' documents, ', Destination.TotalBytes, ' bytes of YAML');
  finally
    Emitter.Free;
    Destination.Free;
  end;
end;

var
  MegaBytes: Integer;
  Scenario: string;
begin
  MegaBytes := StrToIntDef(ParamStr(1), 10);
  Scenario := ParamStr(2);
  if Scenario = '' then
    Scenario := 'manifests';
  if (MegaBytes < 1) or (MegaBytes > High(Integer) div 1000000) then
    raise Exception.Create('size in MB is outside the supported range');
  WriteLn(Format('yaml-fp %s, workload: %s', [YAMLFPVersion, Scenario]));
  case Scenario of
    'manifests', 'single':
      begin
        Input := BuildInput(MegaBytes * 1000000, Scenario = 'single');
        Repetitions := 1;
        Measure('read events (TYAMLParser)', @ReadEvents);
        Measure('read tree (ParseYAMLAll)', @ReadTree);
        Stream := ParseYAMLAll(Input);
        try
          Measure('write tree (SerializeYAML)', @WriteTree);
          Measure('write JSON (YAMLToJSON)', @WriteJSON);
        finally
          Stream.Free;
        end;
      end;
    'small':
      begin
        Input := 'server:'#10'  host: localhost'#10'  ports: [8080, 8081]'#10;
        Repetitions := 10000;
        Measure('read small config', @ReadTree);
      end;
    'lookup':
      begin
        Repetitions := 10000;
        BenchmarkLookups(32);
        BenchmarkLookups(256);
        BenchmarkLookups(4096);
      end;
    'output-text', 'output-stream':
      BenchmarkOutput(MegaBytes, Scenario = 'output-stream');
  else
    raise Exception.Create('expected manifests, single, lookup, small, output-text or output-stream');
  end;
  WriteLn('  Peak FPC heap: ', GetFPCHeapStatus.MaxHeapUsed, ' bytes');
end.
