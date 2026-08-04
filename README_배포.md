# Anchor Master Board — 배포 안내

제주한라대학교 앵커사업 통합 성과관리 대시보드
**Supabase(계정·DB·권한) + Vercel(웹 호스팅)** 구성

## 🌐 접속 주소 (배포 완료)

| 구분 | 주소 |
|---|---|
| **운영 사이트** | <https://anchor-master-board.vercel.app> |
| Supabase 프로젝트 | <https://supabase.com/dashboard/project/tetaegaiwclcwemixqfo> |
| Vercel 프로젝트 | <https://vercel.com/dashboard> |
| 로컬 실행 | <http://localhost:5180> |

### 코드를 수정한 뒤 재배포하는 법
1. `index.html` 수정
2. 수정된 `index.html`을 `배포용/` 폴더에 덮어쓰기
3. <https://vercel.com/dashboard> → 프로젝트 → **Deployments** → 기존 배포 옆 **⋯ → Redeploy**
   (또는 `배포용` 폴더를 <https://vercel.com/new> 에 다시 드래그)

---

## 1단계 — Supabase 프로젝트 생성 (약 5분)

1. <https://supabase.com> 가입 → **New project**
   - Name: `anchor-master-board`
   - Database Password: 기록해 둘 것
   - Region: **Northeast Asia (Seoul)** 권장
2. 좌측 **SQL Editor** → **New query** → `supabase/schema.sql` 전체 붙여넣기 → **Run**
   - 테이블·권한(RLS)·실시간 동기화가 한 번에 생성됩니다.
3. 좌측 **Project Settings → API** 에서 두 값 복사
   - `Project URL`
   - `anon public` 키

## 2단계 — 앱에 연결

`index.html` 상단(약 760행)의 두 상수를 채웁니다.

```js
const SUPA_URL = "https://xxxxxxxx.supabase.co";
const SUPA_KEY = "eyJhbGciOi...";   // anon public key
```

> 값이 비어 있으면 **로컬 모드**(이 PC에만 저장)로 동작합니다.
> 채우면 로그인 화면이 뜨고 온라인 공유 모드로 전환됩니다.

## 3단계 — 최초 총관리자 지정

1. 앱을 열고 **회원가입** → 본인 이름·이메일·비밀번호 입력
2. Supabase **SQL Editor** 에서 실행 (이메일은 본인 것으로)

```sql
update public.profiles
   set role = 'admin', approved = true, division_id = null
 where email = 'inbumsfamily@gmail.com';
```

3. 앱 새로고침 → 총관리자로 로그인됨
   - 배너의 **[총관리자]** 버튼 → 회원 승인·권한·소속 본부 지정

## 4단계 — Vercel 배포

**방법 A. 드래그 앤 드롭 (가장 간단)**
1. <https://vercel.com/new> 접속 → 로그인
2. 프로젝트 폴더를 통째로 드래그 (또는 `index.html`, `vercel.json` 포함 폴더 선택)
3. Deploy → `https://프로젝트명.vercel.app` 발급

**방법 B. GitHub 연동 (수정 시 자동 재배포 — 권장)**
```bash
git init
git add .
git commit -m "Anchor Master Board"
gh repo create anchor-board --private --source=. --push
```
→ Vercel에서 **Import Git Repository** 선택

**배포 후 Supabase 설정**
- Supabase → **Authentication → URL Configuration**
- `Site URL` 에 배포 주소(`https://프로젝트명.vercel.app`) 추가

---

## 권한 체계

| 역할 | 권한 |
|---|---|
| **총관리자** admin | 전체 본부 수정 · 회원 승인/권한 부여 · 배너·전역 설정 · 복원 |
| **본부관리자** manager | 소속 본부의 프로그램·성과지표·예산·업무 관리 |
| **팀원** member | 소속 본부 데이터 수정 · 본인 배정 업무 상태 갱신 |
| **열람** viewer | 전체 조회만 가능 |

권한은 **Supabase RLS(서버)** 에서 강제됩니다. 화면에서 버튼을 숨기는 수준이 아니라,
다른 본부 데이터는 서버가 쓰기를 거부합니다.

## 데이터 구조

| 테이블 | 용도 |
|---|---|
| `profiles` | 회원 계정·역할·소속 본부·승인 상태 |
| `division_state` | 본부별 프로그램·성과지표·예산 (본부별 쓰기 제한) |
| `app_meta` | 비전·배너 사진 등 전역 설정 (총관리자 전용) |
| `tasks` | 업무 스케줄 — 누가·언제까지·무엇을 |
| `budget_lines` | 예산 세목(계획/집행) + `budget_rollup` 뷰로 자동 합계 |
| `audit_log` | 변경 이력 |

## 참고

- **오프라인/로컬 모드**: `SUPA_URL`이 비면 localStorage로만 동작 (기존 방식)
- **백업**: 배너의 `백업` 버튼으로 언제든 JSON 내보내기 가능
- **로컬 실행**: `.claude/launch.json` 의 dev server (포트 5180)
